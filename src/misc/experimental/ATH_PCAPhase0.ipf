#pragma TextEncoding = "UTF-8"
#pragma rtGlobals=3				// Use modern global access method and strict wave access
#pragma DefaultTab={3,20,4}		// Set default tab width in Igor Pro 9 and later
#pragma IgorVersion = 9
#pragma ModuleName = ATH_PCAPhase0
#pragma version = 0.1

// ------------------------------------------------------- //
// Copyright (c) 2022 Evangelos Golias.
// Contact: evangelos.golias@gmail.com
//
//	Permission is hereby granted, free of charge, to any person
//	obtaining a copy of this software and associated documentation
//	files (the "Software"), to deal in the Software without
//	restriction, including without limitation the rights to use,
//	copy, modify, merge, publish, distribute, sublicense, and/or sell
//	copies of the Software, and to permit persons to whom the
//	Software is furnished to do so, subject to the following
//	conditions:
//
//	The above copyright notice and this permission notice shall be
//	included in all copies or substantial portions of the Software.
//
//	THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
//	EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
//	OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
//	NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
//	HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
//	WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//	FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
//	OTHER DEALINGS IN THE SOFTWARE.
// ------------------------------------------------------- //

/// @file ATH_PCAPhase0.ipf
/// @brief Phase 0 checks of the Igor behaviour a PCA and clustering module would rely on.
///
/// Standalone: needs no other Athina file and is not loaded by the launcher.
/// Everything runs on synthetic data in free data folders, so experiment data is
/// not touched. Open this file as a procedure window, compile, then run:
///
///   ATH_PCAPhase0#RunAll()                       // small checks, seconds
///   ATH_PCAPhase0#Benchmark(1024, 1024, 200, 10) // timings; needs a few GB of memory
///   ATH_PCAPhase0#KMeansConvergence(512, 512, 100, 5, 5) // KMeans starts, stop and centring; K=5 is the true count
///
/// Thread safety is checked at compile time; see the blocks at the end of the file.

static Function Report(string checkName, variable passed, string detail)
	printf "%s  %s: %s\r", SelectString(passed, "FAIL", "PASS"), checkName, detail
	return !passed
End

static Function ReportInfo(string checkName, string detail)
	printf "INFO  %s: %s\r", checkName, detail
End

/// @brief Report a check that stopped on a runtime error and clear the error.
static Function ReportAborted(string checkName)
	string message = GetRTErrMessage()
	variable errorCode = GetRTError(1)
	printf "FAIL  %s: stopped with error %d: %s\r", checkName, errorCode, message
	return 1
End

/// @function RunAll
/// @brief Run every small check and print a summary.
/// @returns The number of failed checks.
static Function RunAll()
	DFREF savedDFR = GetDataFolderDFR()
	variable failed = 0, checkFailed

	printf "\r---- ATH_PCAPhase0 on Igor %s ----\r", StringByKey("IGORFILEVERSION", IgorInfo(3))
	try
		checkFailed = CheckEigenOrder(); AbortOnRTE
		failed += checkFailed
	catch
		failed += ReportAborted("CheckEigenOrder")
	endtry
	SetDataFolder savedDFR
	try
		checkFailed = CheckSlabReshape(); AbortOnRTE
		failed += checkFailed
	catch
		failed += ReportAborted("CheckSlabReshape")
	endtry
	SetDataFolder savedDFR
	try
		checkFailed = CheckMatrixOpNaNs(); AbortOnRTE
		failed += checkFailed
	catch
		failed += ReportAborted("CheckMatrixOpNaNs")
	endtry
	SetDataFolder savedDFR
	try
		checkFailed = CheckFreeFolderOutputs(); AbortOnRTE
		failed += checkFailed
	catch
		failed += ReportAborted("CheckFreeFolderOutputs")
	endtry
	SetDataFolder savedDFR
	try
		checkFailed = CheckKMeans(); AbortOnRTE
		failed += checkFailed
	catch
		failed += ReportAborted("CheckKMeans")
	endtry
	MultiThreadingControl setMode=1
	SetDataFolder savedDFR
	try
		checkFailed = CheckScatterRoute(); AbortOnRTE
		failed += checkFailed
	catch
		failed += ReportAborted("CheckScatterRoute")
	endtry
	SetDataFolder savedDFR
	try
		ReportSystemInfo(); AbortOnRTE
	catch
		failed += ReportAborted("ReportSystemInfo")
	endtry
	SetDataFolder savedDFR

	printf "---- %d check(s) failed ----\r", failed
	return failed
End

/// @brief Which order does MatrixEigenV/SYM return, and do vectors match values?
static Function CheckEigenOrder()
	SetDataFolder NewFreeDataFolder()
	Make/D/N=(3,3) matA = 0
	matA[0][0] = 2; matA[1][1] = 2; matA[0][1] = 1; matA[1][0] = 1; matA[2][2] = 5 // eigenvalues 1, 3, 5

	MatrixEigenV/SYM/EVEC matA; AbortOnRTE
	WAVE W_eigenValues, M_eigenVectors
	variable nFound = V_npnts
	string detail
	sprintf detail, "V_npnts=%d, values %g, %g, %g", nFound, W_eigenValues[0], W_eigenValues[1], W_eigenValues[2]
	ReportInfo("Eigen order", detail + SelectString(W_eigenValues[0] < W_eigenValues[2], ": DESCENDING", ": ASCENDING"))

	variable i, lambda, worst = 0
	Make/FREE/D/N=3 vec
	for (i = 0; i < 3; i += 1)
		vec = M_eigenVectors[p][i]
		lambda = W_eigenValues[i]
		MatrixOP/FREE resid = sumSqr(matA x vec - lambda * vec); AbortOnRTE
		worst = max(worst, sqrt(resid[0]))
	endfor
	sprintf detail, "vectors are columns; worst |Av - lambda v| = %g", worst
	return Report("Eigen pairs", nFound == 3 && worst < 1e-10, detail)
End

/// @brief Does the slab copy and /E=1 reshape give rows=pixels, cols=energies, source untouched?
static Function CheckSlabReshape()
	variable nx = 5, ny = 4, nz = 3, y0 = 1, y1 = 2, z0 = 1, z1 = 2
	variable nr = nx * (y1 - y0 + 1), nE = z1 - z0 + 1
	Make/FREE/W/U/N=(nx,ny,nz) src = p + 10 * q + 100 * r
	variable sumBefore = sum(src), typeBefore = WaveType(src)

	Duplicate/FREE/RMD=[][y0,y1][z0,z1] src, slab; AbortOnRTE
	variable slabShapeOK = DimSize(slab, 0) == nx && DimSize(slab, 1) == 2 && DimSize(slab, 2) == 2
	Redimension/D slab
	Redimension/E=1/N=(nr,nE) slab; AbortOnRTE

	Make/FREE/D/N=(nr,nE) expected = mod(p, nx) + 10 * (y0 + floor(p / nx)) + 100 * (z0 + q)
	Duplicate/FREE slab, diffs
	diffs = abs(slab - expected)
	variable worst = WaveMax(diffs)
	variable sourceOK = sum(src) == sumBefore && WaveType(src) == typeBefore

	string detail
	sprintf detail, "slab shape ok=%d, worst element error=%g, source unchanged=%d", slabShapeOK, worst, sourceOK
	variable failed = Report("Slab reshape", slabShapeOK && worst == 0 && sourceOK, detail)

	// One-row slabs are what a small slab size produces.
	Duplicate/FREE/RMD=[][2,2][] src, oneRow; AbortOnRTE
	Redimension/D oneRow
	Redimension/E=1/N=(nx,nz) oneRow; AbortOnRTE
	failed += Report("One-row slab", oneRow[3][2] == src[3][2][2] && oneRow[0][1] == src[0][2][1], "element order kept")
	return failed
End

/// @brief How do the MatrixOP functions planned for pixel weighting treat NaN and zero?
static Function CheckMatrixOpNaNs()
	Make/FREE/D/N=(3,2) dataW = p + 10 * q + 1
	dataW[1][0] = NaN
	Make/FREE/D weights = {1, 0, 1}
	string detail

	MatrixOP/FREE scaledRaw = scaleRows(dataW, weights); AbortOnRTE
	sprintf detail, "scaleRows with weight 0 on NaN gives %g (NaN here means NaNs must be replaced first)", scaledRaw[1][0]
	ReportInfo("NaN times 0", detail)

	MatrixOP/FREE scaled = scaleRows(replaceNaNs(dataW, 0), weights); AbortOnRTE
	variable failed = Report("replaceNaNs then scaleRows", numtype(sum(scaled)) == 0 && scaled[1][0] == 0 && scaled[1][1] == 0 && scaled[2][1] == dataW[2][1], "no NaN left, weighted rows zeroed")

	MatrixOP/FREE nanCount = sumRows(numType(dataW)); AbortOnRTE
	failed += Report("Non-finite pixel test", nanCount[0] == 0 && nanCount[1] != 0 && nanCount[2] == 0, "sumRows(numType()) finds the bad row")

	Make/FREE/D/N=(3,2) withZero = 1
	withZero[2][1] = 0
	MatrixOP/FREE zeroCount = sumRows(equal(withZero, 0)); AbortOnRTE
	failed += Report("Zero pixel test", zeroCount[0] == 0 && zeroCount[2] == 1, "sumRows(equal(,0)) finds the zero row")

	Make/FREE/D/N=(3,2) small = p + q
	MatrixOP/FREE prodMat = small^t x small; AbortOnRTE
	failed += Report("X^t x X", DimSize(prodMat, 0) == 2 && DimSize(prodMat, 1) == 2 && prodMat[0][0] == 5 && prodMat[0][1] == 8 && prodMat[1][1] == 14, "energies x energies with the expected values")

	Make/FREE/S/N=(3,2) singleW = p + q
	MatrixOP/FREE productS = singleW^t x singleW
	sprintf detail, "MatrixOP product of an SP wave has WaveType %d (2=SP, 4=DP)", WaveType(productS)
	ReportInfo("Product type", detail)
	return failed
End

/// @brief Do Igor 9 operation outputs stay in a free folder set as current on the main thread?
static Function CheckFreeFolderOutputs()
	DFREF savedDFR = GetDataFolderDFR()
	WAVE/Z classesBefore = savedDFR:M_KMClasses
	variable existedBefore = WaveExists(classesBefore)
	variable failed = 0

	DFREF privateDFR = NewFreeDataFolder()
	SetDataFolder privateDFR
	Make/D/N=(2,20) pop = (q < 10) ? gnoise(0.1) : 10 + gnoise(0.1)
	KMeans/NCLS=2/INIT=3/SEED=1/OUT=2 pop; AbortOnRTE
	WAVE/Z classesPrivate = privateDFR:M_KMClasses
	WAVE/Z membersPrivate = privateDFR:W_KMMembers
	variable inPrivate = WaveExists(classesPrivate) && WaveExists(membersPrivate)
	SetDataFolder savedDFR
	WAVE/Z classesAfter = savedDFR:M_KMClasses
	failed += Report("Free folder as current", inPrivate && WaveExists(classesAfter) == existedBefore, "outputs stay in the private folder")

	// An abort between try and catch must still restore the folder.
	try
		SetDataFolder NewFreeDataFolder()
		Abort
	catch
		SetDataFolder savedDFR
	endtry
	failed += Report("Folder restore on abort", DataFolderRefsEqual(GetDataFolderDFR(), savedDFR), "catch restores the current folder")
	return failed
End

static Function/WAVE KMeansLabels(WAVE pop, variable nClasses, variable seed)
	KMeans/NCLS=(nClasses)/INIT=3/DIST=2/DEAD=2/OUT=2/TER=2/TERN=1/SEED=(seed) pop; AbortOnRTE
	WAVE W_KMMembers
	Duplicate/FREE W_KMMembers, labelsOut
	return labelsOut
End

/// @brief Check KMeans orientation, seeding, /INW start and /DEAD=1 index compactness.
static Function CheckKMeans()
	SetDataFolder NewFreeDataFolder()
	SetRandomSeed 0.12345
	variable nMembers = 300, failed = 0, i, nDifferent
	string detail
	Make/D/N=(2,300) pop = (p == 0 ? 10 * floor(q / 100) : -5 * floor(q / 100)) + gnoise(0.1)

	WAVE labelsA = KMeansLabels(pop, 3, 1)
	WAVE firstClasses = M_KMClasses
	variable classRows = DimSize(firstClasses, 0), classCols = DimSize(firstClasses, 1)
	variable countSum = 0
	for (i = 0; i < classCols; i += 1)
		countSum += firstClasses[classRows - 1][i]
	endfor
	sprintf detail, "members in columns: labels=%d, classes %d x %d, last row sums to %d", numpnts(labelsA), classRows, classCols, countSum
	failed += Report("KMeans orientation", numpnts(labelsA) == nMembers && classRows == 3 && classCols == 3 && countSum == nMembers && WaveMin(labelsA) == 0 && WaveMax(labelsA) == 2, detail)

	// Same seed, threads on and off.
	WAVE labelsB = KMeansLabels(pop, 3, 1)
	Duplicate/FREE labelsA, differ
	differ = labelsA != labelsB
	failed += Report("KMeans same seed", sum(differ) == 0, "repeat run gives identical labels")

	MultiThreadingControl setMode=0
	WAVE labelsNoThreads = KMeansLabels(pop, 3, 1)
	MultiThreadingControl setMode=1
	differ = labelsA != labelsNoThreads
	nDifferent = sum(differ)
	sprintf detail, "%d label(s) differ with automatic threading off", nDifferent
	failed += Report("KMeans thread independence", nDifferent == 0, detail)

	// Start from known centres; the middle one is far from every member and must die.
	Make/D/N=(2,4) centres
	centres[0][0] = 0;   centres[1][0] = 0
	centres[0][1] = 1e6; centres[1][1] = 1e6
	centres[0][2] = 10;  centres[1][2] = -5
	centres[0][3] = 20;  centres[1][3] = -10
	KMeans/NCLS=4/INIT=2/INW=centres/DIST=2/DEAD=1/OUT=2/TER=2/TERN=1 pop; AbortOnRTE
	WAVE W_KMMembers
	WAVE afterClasses = M_KMClasses
	variable classesLeft = DimSize(afterClasses, 1)
	sprintf detail, "4 requested, %d left, largest label %g (compact if smaller than the count left)", classesLeft, WaveMax(W_KMMembers)
	failed += Report("KMeans /DEAD=1 compact", classesLeft == 3 && WaveMax(W_KMMembers) == 2, detail)
	failed += Report("KMeans /INIT=2 /INW", W_KMMembers[0] != W_KMMembers[150] && W_KMMembers[150] != W_KMMembers[299] && W_KMMembers[0] == W_KMMembers[99], "blobs recovered from the given centres")
	return failed
End

/// @brief Accumulate the uncentred scatter matrix over y-slabs.
/// @param mask Optional 2D wave, non-zero meaning included; pass $"" for none.
static Function/WAVE BuildScatter(WAVE w3d, variable slabNy, WAVE/Z mask)
	variable nx = DimSize(w3d, 0), ny = DimSize(w3d, 1), nE = DimSize(w3d, 2)
	variable yFirst, yLast, nr
	Make/FREE/D/N=(nE,nE) scatter = 0
	for (yFirst = 0; yFirst < ny; yFirst += slabNy)
		yLast = min(yFirst + slabNy - 1, ny - 1)
		nr = nx * (yLast - yFirst + 1)
		Duplicate/FREE/RMD=[][yFirst,yLast][] w3d, slab
		Redimension/D slab
		Redimension/E=1/N=(nr,nE) slab
		Make/FREE/D/N=(nr) weights = 1
		if (WaveExists(mask))
			weights = mask[mod(p, nx)][yFirst + floor(p / nx)] != 0
		endif
		MatrixOP/FREE weighted = scaleRows(replaceNaNs(slab, 0), weights)
		MatrixOP/FREE increment = weighted^t x weighted
		scatter += increment
	endfor
	return scatter
End

/// @brief Eigendecompose in the current data folder and sort by descending eigenvalue.
/// @returns A wave of two wave references: values, then vectors in columns.
static Function/WAVE SortedEigen(WAVE scatter)
	MatrixEigenV/SYM/EVEC scatter
	WAVE W_eigenValues, M_eigenVectors
	variable nFound = V_npnts, nE = DimSize(scatter, 0)
	Duplicate/FREE/R=[0, nFound - 1] W_eigenValues, sortedValues
	Make/FREE/N=(nFound) order = p
	Sort/R sortedValues, sortedValues, order
	Make/FREE/D/N=(nE,nFound) sortedVectors = M_eigenVectors[p][order[q]]
	Make/FREE/WAVE/N=2 result
	result[0] = sortedValues
	result[1] = sortedVectors
	return result
End

/// @brief Validate the slab scatter route against MatrixSVD on a phantom with three spectra.
static Function CheckScatterRoute()
	SetDataFolder NewFreeDataFolder()
	SetRandomSeed 0.54321
	variable nx = 64, ny = 64, nE = 40, failed = 0, i, row
	string detail
	Make/FREE/S/N=(nx,ny,nE) src = 100 + 1000 * (p / nx) * Gauss(r, 10, 3) + 1000 * (q / ny) * Gauss(r, 20, 3) + 1000 * (1 - p / nx) * Gauss(r, 30, 3) + gnoise(2)

	WAVE scatter = BuildScatter(src, ny, $"")
	WAVE slabs7 = BuildScatter(src, 7, $"")
	WAVE slabs1 = BuildScatter(src, 1, $"")
	Duplicate/FREE scatter, relDiff
	relDiff = abs(scatter - slabs7) / WaveMax(scatter)
	variable worst7 = WaveMax(relDiff)
	relDiff = abs(scatter - slabs1) / WaveMax(scatter)
	variable worst1 = WaveMax(relDiff)
	sprintf detail, "worst relative change: 7 rows per slab %g, 1 row per slab %g", worst7, worst1
	failed += Report("Slab size invariance", worst7 < 1e-10 && worst1 < 1e-10, detail)

	// A mask must give the same matrix as analysing only the included pixels.
	Make/FREE/B/U/N=(nx,ny) mask = q < 32
	WAVE masked = BuildScatter(src, 7, mask)
	Duplicate/FREE/RMD=[][0,31][] src, half
	WAVE direct = BuildScatter(half, 32, $"")
	Duplicate/FREE masked, maskDiff
	maskDiff = abs(masked - direct) / WaveMax(direct)
	sprintf detail, "worst relative difference from the cropped stack %g", WaveMax(maskDiff)
	failed += Report("Zeroed rows act as a mask", WaveMax(maskDiff) < 1e-10, detail)

	WAVE/WAVE eigenPair = SortedEigen(scatter)
	WAVE sortedValues = eigenPair[0]
	WAVE sortedVectors = eigenPair[1]
	variable traceValue = 0
	for (i = 0; i < nE; i += 1)
		traceValue += scatter[i][i]
	endfor
	sprintf detail, "sum of eigenvalues / trace - 1 = %g", sum(sortedValues) / traceValue - 1
	failed += Report("Eigenvalues sum to trace", abs(sum(sortedValues) / traceValue - 1) < 1e-10, detail)

	Duplicate/FREE src, flat
	Redimension/D flat
	Redimension/E=1/N=(nx * ny,nE) flat
	MatrixSVD/DACA/U=1/V=1 flat; AbortOnRTE
	WAVE M_VT, W_W
	variable cosine, worstCosine = 1, worstValue = 0
	for (i = 0; i < 4; i += 1)
		cosine = 0
		for (row = 0; row < nE; row += 1)
			cosine += M_VT[i][row] * sortedVectors[row][i]
		endfor
		worstCosine = min(worstCosine, abs(cosine))
		worstValue = max(worstValue, abs(W_W[i]^2 / sortedValues[i] - 1))
	endfor
	sprintf detail, "first 4 components: smallest |cos| %.8f, worst eigenvalue ratio error %g", worstCosine, worstValue
	failed += Report("Agreement with MatrixSVD", worstCosine > 0.9999 && worstValue < 1e-8, detail)
	return failed
End

/// @brief Print raw values whose units and contents the docs leave open.
static Function ReportSystemInfo()
	string systemInfo = IgorInfo(0)
	ReportInfo("PHYSMEM (check the units)", StringByKey("PHYSMEM", systemInfo))
	ReportInfo("USEDPHYSMEM (check the units)", StringByKey("USEDPHYSMEM", systemInfo))
	ReportInfo("UniqueName for a data folder", UniqueName("stack_PCA", 11, 0))
	SetDataFolder NewFreeDataFolder()
	MultiThreadingControl getThresholds
	WAVE W_MultiThreadingArraySizes
	string labels = "", thisLabel
	variable i
	for (i = 0; i < DimSize(W_MultiThreadingArraySizes, 0); i += 1)
		thisLabel = GetDimLabel(W_MultiThreadingArraySizes, 0, i)
		labels += thisLabel + ";"
	endfor
	ReportInfo("Automatically multithreaded operations", labels)
End

static Function ElapsedSeconds(variable timerRef)
	return StopMSTimer(timerRef) / 1e6
End

/// @function Benchmark
/// @brief Time every step of the proposed pipeline on a synthetic unsigned 16-bit stack.
/// @details Prints elapsed seconds and Igor's used memory. Peak memory inside KMeans is
/// not visible from here, so watch Activity Monitor during the two KMeans steps.
/// @param nx,ny,nE Stack size.
/// @param nKeep Number of components to project and cluster.
static Function Benchmark(variable nx, variable ny, variable nE, variable nKeep)
	DFREF savedDFR = GetDataFolderDFR()
	SetDataFolder NewFreeDataFolder()
	SetRandomSeed 0.2468
	variable nPixels = nx * ny, nClasses = max(5, 2 * nKeep), sampleSize = min(100000, nPixels)
	variable slabNy = max(1, floor(256e6 / (8 * nx * nE)))
	variable timerRef, yFirst, yLast, nr, firstRow

	printf "\r---- Benchmark %d x %d x %d, keep %d, K=%d, %d row(s) per slab ----\r", nx, ny, nE, nKeep, nClasses, slabNy
	printf "Used memory at start: %s\r", StringByKey("USEDPHYSMEM", IgorInfo(0))

	timerRef = StartMSTimer
	Make/W/U/N=(nx,ny,nE) src
	Multithread src = 1000 + 300 * (p / nx) * Gauss(r, nE / 3, nE / 12) + 300 * (q / ny) * Gauss(r, 2 * nE / 3, nE / 12) + gnoise(20)
	printf "Make stack: %.2f s\r", ElapsedSeconds(timerRef)

	timerRef = StartMSTimer
	WAVE scatter = BuildScatter(src, slabNy, $"")
	printf "Scatter matrix: %.2f s\r", ElapsedSeconds(timerRef)

	timerRef = StartMSTimer
	WAVE/WAVE eigenPair = SortedEigen(scatter)
	WAVE sortedVectors = eigenPair[1]
	Duplicate/FREE/RMD=[][0,nKeep - 1] sortedVectors, kept
	printf "Eigendecomposition: %.2f s\r", ElapsedSeconds(timerRef)

	timerRef = StartMSTimer
	Make/FREE/S/N=(nPixels,nKeep) scores
	for (yFirst = 0; yFirst < ny; yFirst += slabNy)
		yLast = min(yFirst + slabNy - 1, ny - 1)
		nr = nx * (yLast - yFirst + 1)
		firstRow = nx * yFirst
		Duplicate/FREE/RMD=[][yFirst,yLast][] src, slab
		Redimension/D slab
		Redimension/E=1/N=(nr,nE) slab
		MatrixOP/FREE slabScores = slab x kept
		scores[firstRow, firstRow + nr - 1][] = slabScores[p - firstRow][q]
	endfor
	printf "Projection: %.2f s\r", ElapsedSeconds(timerRef)

	MatrixOP/FREE pop = subtractMean(scores^t, 2)
	Make/FREE/D/N=(sampleSize) picks = min(floor(abs(enoise(nPixels))), nPixels - 1)
	Make/D/N=(nKeep,sampleSize) popSample = pop[p][picks[q]]

	timerRef = StartMSTimer
	KMeans/NCLS=(nClasses)/INIT=3/DIST=2/DEAD=2/OUT=2/TER=2/TERN=1/SEED=1 pop
	printf "Reference, KMeans /INIT=3 on all %d pixels, TERN=1: %.2f s\r", nPixels, ElapsedSeconds(timerRef)
	WAVE fullClasses = M_KMClasses
	WAVE fullMembers = W_KMMembers
	Duplicate/FREE fullMembers, fullLabels
	printf "Reference: WCSS %.7g, classes used %d of %d\r", KMeansWCSS(pop, fullClasses, fullLabels), UsedClasses(fullClasses), nClasses

	timerRef = StartMSTimer
	WAVE centresRandom = FitOnSample(popSample, nClasses, 0)
	printf "Fit on %d sampled pixels, /INIT=3, TERN=1: %.2f s\r", sampleSize, ElapsedSeconds(timerRef)
	AssignAllPixels("/INIT=3 sample fit, 1 iteration", pop, centresRandom, 1, fullLabels)
	AssignAllPixels("/INIT=3 sample fit, 2 iterations", pop, centresRandom, 2, fullLabels)

	timerRef = StartMSTimer
	WAVE centresPlus = FitOnSample(popSample, nClasses, 1)
	printf "Fit on %d sampled pixels, k-means++, TERN=1: %.2f s\r", sampleSize, ElapsedSeconds(timerRef)
	AssignAllPixels("k-means++ sample fit, 1 iteration", pop, centresPlus, 1, fullLabels)
	AssignAllPixels("k-means++ sample fit, 2 iterations", pop, centresPlus, 2, fullLabels)

	printf "Used memory at end: %s\r", StringByKey("USEDPHYSMEM", IgorInfo(0))
	SetDataFolder savedDFR
	return 0
End

/// @brief Count the classes with members; the last row of M_KMClasses holds member counts.
static Function UsedClasses(WAVE classes)
	variable classIndex, used = 0
	for (classIndex = 0; classIndex < DimSize(classes, 1); classIndex += 1)
		used += classes[DimSize(classes, 0) - 1][classIndex] > 0
	endfor
	return used
End

/// @brief Within-cluster sum of squares of a KMeans result.
static Function KMeansWCSS(WAVE pop, WAVE classes, WAVE labels)
	Make/FREE/D/N=(DimSize(pop, 0),DimSize(pop, 1)) residual = pop[p][q] - classes[p][labels[q]]
	MatrixOP/FREE wcssWave = sumSqr(residual)
	return wcssWave[0]
End

/// @brief Run KMeans to TERN=1 on a sample and return its centres, without the member-count row.
static Function/WAVE FitOnSample(WAVE popSample, variable nClasses, variable usePlusPlus)
	if (usePlusPlus)
		WAVE starts = KMeansPlusPlus(popSample, nClasses, 1, DimSize(popSample, 1))
		KMeans/NCLS=(nClasses)/INIT=2/INW=starts/DIST=2/DEAD=2/OUT=1/TER=2/TERN=1 popSample; AbortOnRTE
	else
		KMeans/NCLS=(nClasses)/INIT=3/DIST=2/DEAD=2/OUT=1/TER=2/TERN=1/SEED=1 popSample; AbortOnRTE
	endif
	WAVE M_KMClasses
	Duplicate/FREE/R=[0, DimSize(M_KMClasses, 0) - 2][] M_KMClasses, fittedCentres
	return fittedCentres
End

/// @brief Run a fixed number of iterations on all pixels from given centres and print time and quality.
static Function AssignAllPixels(string runName, WAVE pop, WAVE centres, variable iterations, WAVE referenceLabels)
	variable timerRef = StartMSTimer
	KMeans/NCLS=(DimSize(centres, 1))/INIT=2/INW=centres/DIST=2/DEAD=2/OUT=2/TER=1/TERN=(iterations) pop; AbortOnRTE
	variable seconds = ElapsedSeconds(timerRef)
	WAVE M_KMClasses, W_KMMembers
	WAVE crossTab = Contingency(W_KMMembers, referenceLabels, WaveMax(W_KMMembers) + 1, WaveMax(referenceLabels) + 1)
	printf "%s: %.2f s; WCSS %.7g; classes used %d; ARI with reference %.3f\r", runName, seconds, KMeansWCSS(pop, M_KMClasses, W_KMMembers), UsedClasses(M_KMClasses), AdjustedRand(crossTab)
End

/// @brief Cross-tabulate two label waves: rows from labelsA, columns from labelsB.
static Function/WAVE Contingency(WAVE labelsA, WAVE labelsB, variable nA, variable nB)
	Make/FREE/D/N=(nA,nB) crossTab = 0
	variable i, nMembers = numpnts(labelsA)
	for (i = 0; i < nMembers; i += 1)
		crossTab[labelsA[i]][labelsB[i]] += 1
	endfor
	return crossTab
End

/// @brief Adjusted Rand index of a contingency table: 1 for identical partitions, near 0 for chance.
static Function AdjustedRand(WAVE crossTab)
	variable nA = DimSize(crossTab, 0), nB = DimSize(crossTab, 1), i, j, rowSum, colSum
	variable total = sum(crossTab), sumCells = 0, sumRows = 0, sumCols = 0
	for (i = 0; i < nA; i += 1)
		rowSum = 0
		for (j = 0; j < nB; j += 1)
			rowSum += crossTab[i][j]
			sumCells += crossTab[i][j] * (crossTab[i][j] - 1) / 2
		endfor
		sumRows += rowSum * (rowSum - 1) / 2
	endfor
	for (j = 0; j < nB; j += 1)
		colSum = 0
		for (i = 0; i < nA; i += 1)
			colSum += crossTab[i][j]
		endfor
		sumCols += colSum * (colSum - 1) / 2
	endfor
	variable expected = sumRows * sumCols / (total * (total - 1) / 2)
	return (sumCells - expected) / ((sumRows + sumCols) / 2 - expected)
End

/// @brief Fraction of all pixels in the majority true region of their cluster.
static Function Purity(WAVE crossTab)
	variable i, j, largest, correct = 0
	for (i = 0; i < DimSize(crossTab, 0); i += 1)
		largest = 0
		for (j = 0; j < DimSize(crossTab, 1); j += 1)
			largest = max(largest, crossTab[i][j])
		endfor
		correct += largest
	endfor
	return correct / sum(crossTab)
End

/// @brief Fraction of one true region's pixels in clusters where that region is the majority.
static Function RegionRecall(WAVE crossTab, variable region)
	variable i, j, largest, recovered = 0, regionTotal = 0
	for (i = 0; i < DimSize(crossTab, 0); i += 1)
		largest = 0
		for (j = 0; j < DimSize(crossTab, 1); j += 1)
			largest = max(largest, crossTab[i][j])
		endfor
		regionTotal += crossTab[i][region]
		if (crossTab[i][region] > 0 && crossTab[i][region] == largest)
			recovered += crossTab[i][region]
		endif
	endfor
	return recovered / regionTotal
End

/// @brief Pick random members of a population, keeping them as columns.
static Function/WAVE SampleMembers(WAVE pop, variable sampleSize)
	variable nMembers = DimSize(pop, 1)
	sampleSize = min(sampleSize, nMembers)
	Make/FREE/D/N=(sampleSize) picks = floor(abs(enoise(nMembers)))
	picks = min(picks, nMembers - 1)
	Make/FREE/D/N=(DimSize(pop, 0),sampleSize) sampled = pop[p][picks[q]]
	return sampled
End

/// @brief Choose starting centres by k-means++ seeding on a sample of the population.
/// @details The first centre is a random member. Each further one is a member drawn with
/// probability proportional to its squared distance from the nearest centre so far.
/// @returns Centres in columns, for KMeans/INIT=2/INW.
static Function/WAVE KMeansPlusPlus(WAVE pop, variable nClasses, variable seed, variable sampleSize)
	SetRandomSeed mod(seed * 0.0917, 1)
	WAVE sampled = SampleMembers(pop, sampleSize)
	variable nDims = DimSize(sampled, 0), nSample = DimSize(sampled, 1), classIndex, pick, total
	Make/FREE/D/N=(nDims,nClasses) centres
	Make/FREE/D/N=(nDims) centre
	Make/FREE/D/N=(nSample) nearest = inf, cumulative

	pick = min(floor(abs(enoise(nSample))), nSample - 1)
	for (classIndex = 0; classIndex < nClasses; classIndex += 1)
		centre = sampled[p][pick]
		centres[][classIndex] = centre[p]
		MatrixOP/FREE distances = (sumCols(magSqr(sampled - colRepeat(centre, nSample))))^t; AbortOnRTE
		nearest = min(nearest[p], distances[p][0])
		cumulative = nearest[p]
		cumulative[1,] = cumulative[p - 1] + nearest[p]
		total = cumulative[nSample - 1]
		if (total > 0)
			pick = BinarySearch(cumulative, abs(enoise(total))) + 1
			pick = min(max(pick, 0), nSample - 1)
		else
			pick = min(floor(abs(enoise(nSample))), nSample - 1)
		endif
	endfor
	return centres
End

/// @brief Run five seeds of one KMeans setup against the known regions and print one line.
/// @param usePlusPlus 1 for k-means++ starts through /INW, 0 for Igor's /INIT=3.
/// @returns The labels of the first seed.
static Function/WAVE RunKMeansVariant(string variantName, WAVE pop, WAVE truth, variable nRegions, variable nClasses, variable tolerance, variable usePlusPlus)
	variable seed, timerRef, seconds = 0, wcssValue, wcssMin = inf, wcssMax = -inf, usedMin = inf, columnsMin = inf
	variable ariValue, ariMin = inf, ariMax = -inf, purityMin = inf, rareMin = inf, agreeMin = inf
	for (seed = 1; seed <= 5; seed += 1)
		timerRef = StartMSTimer
		if (usePlusPlus)
			WAVE starts = KMeansPlusPlus(pop, nClasses, seed, 100000)
			KMeans/NCLS=(nClasses)/INIT=2/INW=starts/DIST=2/DEAD=2/OUT=2/TER=2/TERN=(tolerance) pop; AbortOnRTE
		else
			KMeans/NCLS=(nClasses)/INIT=3/DIST=2/DEAD=2/OUT=2/TER=2/TERN=(tolerance)/SEED=(seed) pop; AbortOnRTE
		endif
		seconds += ElapsedSeconds(timerRef)
		WAVE W_KMMembers, M_KMClasses

		usedMin = min(usedMin, UsedClasses(M_KMClasses))
		columnsMin = min(columnsMin, DimSize(M_KMClasses, 1))

		Make/FREE/D/N=(DimSize(pop, 0),DimSize(pop, 1)) residual = pop[p][q] - M_KMClasses[p][W_KMMembers[q]]
		MatrixOP/FREE wcssWave = sumSqr(residual)
		wcssValue = wcssWave[0]
		wcssMin = min(wcssMin, wcssValue)
		wcssMax = max(wcssMax, wcssValue)

		WAVE crossTab = Contingency(W_KMMembers, truth, nClasses, nRegions)
		ariValue = AdjustedRand(crossTab)
		ariMin = min(ariMin, ariValue)
		ariMax = max(ariMax, ariValue)
		purityMin = min(purityMin, Purity(crossTab))
		rareMin = min(rareMin, RegionRecall(crossTab, nRegions - 1))

		if (seed == 1)
			Duplicate/FREE W_KMMembers, firstLabels
		else
			WAVE agreement = Contingency(W_KMMembers, firstLabels, nClasses, nClasses)
			agreeMin = min(agreeMin, AdjustedRand(agreement))
		endif
	endfor
	printf "%s: mean %.2f s; M_KMClasses columns >= %d; classes used >= %d; WCSS %.7g to %.7g; truth ARI %.3f to %.3f; purity >= %.3f; rare region recall >= %.3f; seed agreement ARI >= %.3f\r", variantName, seconds / 5, columnsMin, usedMin, wcssMin, wcssMax, ariMin, ariMax, purityMin, rareMin, agreeMin
	return firstLabels
End

/// @function KMeansConvergence
/// @brief Test KMeans starts, stopping and PCA centring on a phantom with known regions.
/// @details Four stripes plus one small central region (about 0.6% of pixels), each with
/// its own absorption peak. Every line runs five seeds.
/// @param nx,ny,nE Stack size.
/// @param nKeep Number of components to cluster.
/// @param nClasses Number of KMeans classes; 5 is the true count.
static Function KMeansConvergence(variable nx, variable ny, variable nE, variable nKeep, variable nClasses)
	DFREF savedDFR = GetDataFolderDFR()
	try
		SetDataFolder NewFreeDataFolder()
		SetRandomSeed 0.13579
		variable nPixels = nx * ny, nRegions = 5, halfSize = max(2, round(0.04 * nx))
		variable planned = max(1, nPixels / 1000)
		printf "\r---- KMeans convergence %d x %d x %d, keep %d, K=%d, planned TERN=%d ----\r", nx, ny, nE, nKeep, nClasses, planned

		Make/FREE/D/N=(nx,ny) truth = floor(4 * p / nx)
		truth = (abs(p - nx / 2) < halfSize && abs(q - ny / 2) < halfSize) ? 4 : truth
		Make/FREE/S/N=(nx,ny,nE) src = 1000 + 300 * exp(-((r - nE * (truth[p][q] + 1) / 6) / (nE / 20))^2) + gnoise(20)
		Redimension/E=1/N=(nPixels) truth

		Duplicate/FREE src, flat
		Redimension/D flat
		Redimension/E=1/N=(nPixels,nE) flat

		// Uncentred PCA, as the report proposes.
		WAVE scatter = BuildScatter(src, ny, $""); AbortOnRTE
		WAVE/WAVE eigenU = SortedEigen(scatter); AbortOnRTE
		WAVE vectorsU = eigenU[1]
		Duplicate/FREE/RMD=[][0,nKeep - 1] vectorsU, keptU
		MatrixOP/FREE popU = (flat x keptU)^t; AbortOnRTE
		MatrixOP/FREE popUShifted = subtractMean(popU, 2); AbortOnRTE

		// Centred PCA: remove the mean from the scatter matrix.
		MatrixOP/FREE columnSums = sumCols(flat); AbortOnRTE
		Make/FREE/D/N=(nE,nE) scatterC = scatter[p][q] - columnSums[0][p] * columnSums[0][q] / nPixels
		WAVE/WAVE eigenC = SortedEigen(scatterC); AbortOnRTE
		WAVE vectorsC = eigenC[1]
		Duplicate/FREE/RMD=[][0,nKeep - 1] vectorsC, keptC
		MatrixOP/FREE popC = (flat x keptC)^t; AbortOnRTE
		MatrixOP/FREE popCShifted = subtractMean(popC, 2); AbortOnRTE

		RunKMeansVariant("Uncentred PCA, raw scores, TERN=1, /INIT=3", popU, truth, nRegions, nClasses, 1, 0)
		WAVE labelsRaw = RunKMeansVariant("Uncentred PCA, raw scores, TERN=1, k-means++", popU, truth, nRegions, nClasses, 1, 1)
		RunKMeansVariant("Uncentred PCA, shifted scores, TERN=1, /INIT=3", popUShifted, truth, nRegions, nClasses, 1, 0)
		WAVE labelsShifted = RunKMeansVariant("Uncentred PCA, shifted scores, TERN=1, k-means++", popUShifted, truth, nRegions, nClasses, 1, 1)
		RunKMeansVariant("Uncentred PCA, shifted scores, planned stop, k-means++", popUShifted, truth, nRegions, nClasses, planned, 1)
		RunKMeansVariant("Centred PCA, shifted scores, TERN=1, /INIT=3", popCShifted, truth, nRegions, nClasses, 1, 0)
		RunKMeansVariant("Centred PCA, shifted scores, TERN=1, k-means++", popCShifted, truth, nRegions, nClasses, 1, 1)

		// With the same starting members, shifting every score should not change the result.
		Duplicate/FREE labelsRaw, differ
		differ = labelsRaw != labelsShifted
		string detail
		sprintf detail, "%d label(s) differ between raw and shifted scores with k-means++ (seed 1)", sum(differ)
		Report("Score shift invariance", sum(differ) == 0, detail)
	catch
		ReportAborted("KMeansConvergence")
	endtry
	SetDataFolder savedDFR
	return 0
End

// ------------------------------------------------------- //
// Thread safety compile checks. Change one 0 to 1 and compile: a compile error
// means that operation cannot be called from a ThreadSafe function. Set it back
// to 0 afterwards, or this file will not compile.
// ------------------------------------------------------- //

#if 1
ThreadSafe static Function ThreadCheckKMeans(WAVE pop)
	KMeans pop
End
#endif

#if 0
ThreadSafe static Function ThreadCheckMatrixEigenV(WAVE matA)
	MatrixEigenV/SYM/EVEC matA
End
#endif

#if 0
ThreadSafe static Function ThreadCheckMatrixSVD(WAVE matA)
	MatrixSVD matA
End
#endif
