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
/// @brief Test the proposed PCA and clustering on the real stack in the top graph.
///
/// Experimental and not loaded by the launcher; needs Athina. The source wave is only
/// read and results go to a new folder beside it. The synthetic checks are in commit f6285d4.
///
///   ATH_PCAPhase0#RealStackTest()                        // pre-edge: first 10% of layers
///   ATH_PCAPhase0#RealStackTest(preFirst=0, preLast=9)   // use preLast=nLayers-1 for the mean
///   ATH_PCAPhase0#RealStackTest(noNorm=1, nKeep=4, nClasses=8)
///   ATH_PCAPhase0#RealStackTest(nKeep=7, nClasses=14, whiten=1)   // equal weight per component
///   ATH_PCAPhase0#KnownAnswerTest()                      // synthetic data with known phases and spectra

/// @brief One y-slab as a double precision matrix: rows are pixels, columns are layers.
static Function/WAVE RawSlab(WAVE w3d, variable yFirst, variable slabNy)
	variable yLast = min(yFirst + slabNy, DimSize(w3d, 1)) - 1
	Duplicate/FREE/RMD=[][yFirst,yLast][] w3d, slab
	Redimension/D slab
	Redimension/E=1/N=(DimSize(w3d, 0) * (yLast - yFirst + 1),DimSize(w3d, 2)) slab
	return slab
End

static Function/WAVE WeightedSlab(WAVE w3d, WAVE rowW, WAVE colW, variable yFirst, variable slabNy)
	WAVE slab = RawSlab(w3d, yFirst, slabNy)
	variable first = DimSize(w3d, 0) * yFirst
	Duplicate/FREE/R=[first, first + DimSize(slab, 0) - 1] rowW, slabW
	MatrixOP/FREE weighted = scaleCols(scaleRows(replaceNaNs(slab, 0), slabW), colW)
	return weighted
End

static Function/WAVE Scatter(WAVE w3d, WAVE rowW, WAVE colW, variable slabNy)
	variable yFirst
	Make/FREE/D/N=(DimSize(w3d, 2),DimSize(w3d, 2)) total = 0
	for (yFirst = 0; yFirst < DimSize(w3d, 1); yFirst += slabNy)
		WAVE weighted = WeightedSlab(w3d, rowW, colW, yFirst, slabNy)
		MatrixOP/FREE increment = weighted^t x weighted
		total += increment
	endfor
	return total
End

/// @brief Pixel weights for a split-half, with the denominator taken only from that half's pre-edge layers.
static Function/WAVE HalfWeights(WAVE w3d, WAVE rowW, WAVE colW, variable preFirst, variable preLast, variable noNorm, variable slabNy)
	Duplicate/FREE/R=[preFirst,preLast] colW, preW
	variable nPre = sum(preW), yFirst, first
	if (noNorm || nPre == 0)
		if (!noNorm)
			print "Split-half: a half has no denominator layers, so it shares the full denominator."
		endif
		return rowW
	endif
	Duplicate/FREE rowW, halfW
	for (yFirst = 0; yFirst < DimSize(w3d, 1); yFirst += slabNy)
		WAVE slab = RawSlab(w3d, yFirst, slabNy)
		Duplicate/FREE/RMD=[][preFirst,preLast] slab, denomLayers
		MatrixOP/FREE rowSums = denomLayers x preW
		first = DimSize(w3d, 0) * yFirst
		halfW[first, first + DimSize(slab, 0) - 1] = (rowW[p] > 0 && rowSums[p - first][0] > 0) ? nPre / rowSums[p - first][0] : 0
	endfor
	return halfW
End

/// @brief Eigenvectors in columns by descending eigenvalue; W_eigenValues is sorted to match.
static Function/WAVE SortedVectors(WAVE scatterW)
	MatrixEigenV/SYM/EVEC scatterW
	WAVE W_eigenValues, M_eigenVectors
	Redimension/N=(V_npnts) W_eigenValues
	Make/FREE/N=(V_npnts) order = p
	Sort/R W_eigenValues, W_eigenValues, order
	Make/FREE/D/N=(DimSize(scatterW, 0),V_npnts) sorted = M_eigenVectors[p][order[q]]
	return sorted
End

/// @brief Scores with rows as pixels and columns as components; NaN at excluded pixels.
static Function/WAVE Scores(WAVE w3d, WAVE rowW, WAVE colW, WAVE vectors, variable nComps, variable slabNy)
	variable yFirst, first
	Duplicate/FREE/RMD=[][0,nComps - 1] vectors, kept
	Make/FREE/S/N=(numpnts(rowW),nComps) flat
	for (yFirst = 0; yFirst < DimSize(w3d, 1); yFirst += slabNy)
		WAVE weighted = WeightedSlab(w3d, rowW, colW, yFirst, slabNy)
		MatrixOP/FREE slabScores = weighted x kept
		first = DimSize(w3d, 0) * yFirst
		flat[first, first + DimSize(slabScores, 0) - 1][] = slabScores[p - first][q]
	endfor
	flat = rowW[p] > 0 ? flat[p][q] : NaN
	return flat
End

/// @brief Pearson r over the elements where both waves are finite.
static Function FiniteCorrelation(WAVE waveA, WAVE waveB)
	MatrixOP/FREE finiteA = zapNaNs(waveA + 0 * waveB)
	MatrixOP/FREE finiteB = zapNaNs(waveB + 0 * waveA)
	return StatsCorrelation(finiteA, finiteB)
End

/// @brief Correlation between neighbouring rows of a 2D wave.
static Function LagCorrelation(WAVE w)
	Duplicate/FREE/R=[0, DimSize(w, 0) - 2][] w, lower
	Duplicate/FREE/R=[1, DimSize(w, 0) - 1][] w, upper
	return FiniteCorrelation(lower, upper)
End

/// @brief k-means++ seeding: each new centre is drawn with probability proportional to squared distance.
static Function/WAVE KMeansPlusPlus(WAVE pop, variable nClasses, variable seed)
	SetRandomSeed mod(seed * 0.0917, 1)
	variable nMembers = DimSize(pop, 1), classIndex, pick = min(floor(abs(enoise(nMembers))), nMembers - 1)
	Make/FREE/D/N=(DimSize(pop, 0),nClasses) centres
	Make/FREE/D/N=(DimSize(pop, 0)) centre
	Make/FREE/D/N=(nMembers) nearest = inf, cumulative
	for (classIndex = 0; classIndex < nClasses; classIndex += 1)
		centre = pop[p][pick]
		centres[][classIndex] = centre[p]
		MatrixOP/FREE distances = (sumCols(magSqr(pop - colRepeat(centre, nMembers))))^t
		nearest = min(nearest[p], distances[p][0])
		cumulative = nearest[p]
		cumulative[1,] = cumulative[p - 1] + nearest[p]
		pick = min(BinarySearch(cumulative, abs(enoise(cumulative[nMembers - 1]))) + 1, nMembers - 1)
		pick = max(pick, 0)
	endfor
	return centres
End

/// @brief Fit five k-means++ restarts on a sample and return the lowest-WCSS centres.
static Function/WAVE BestSampleFit(WAVE sampled, variable nClasses)
	variable seed, wcss, wcssMin = inf, wcssMax = -inf
	for (seed = 1; seed <= 5; seed += 1)
		WAVE starts = KMeansPlusPlus(sampled, nClasses, seed)
		KMeans/NCLS=(nClasses)/INIT=2/INW=starts/DIST=2/DEAD=2/OUT=2/TER=2/TERN=1 sampled
		WAVE M_KMClasses, W_KMMembers
		Make/FREE/D/N=(DimSize(sampled, 0),DimSize(sampled, 1)) resid = (sampled[p][q] - M_KMClasses[p][W_KMMembers[q]])^2
		wcss = sum(resid)
		wcssMax = max(wcssMax, wcss)
		if (wcss < wcssMin)
			wcssMin = wcss
			Duplicate/FREE/R=[0, DimSize(M_KMClasses, 0) - 2][] M_KMClasses, candidate
			WAVE best = candidate
		endif
	endfor
	printf "Sample fit: WCSS %.7g to %.7g over 5 restarts\r", wcssMin, wcssMax
	return best
End

static Function RealStackTest([variable preFirst, variable preLast, variable noNorm, variable nKeep, variable nClasses, variable minSignal, variable whiten])
	WAVE/Z w3d = ATH_Graph#TopImageToWaveRef()
	if (!WaveExists(w3d) || WaveDims(w3d) != 3)
		print "RealStackTest: bring a graph showing a 3D wave to the front."
		return -1
	endif
	preFirst = ParamIsDefault(preFirst) ? 0 : preFirst
	preLast = ParamIsDefault(preLast) ? max(preFirst + 2, floor(0.1 * DimSize(w3d, 2)) - 1) : preLast
	DFREF savedDFR = GetDataFolderDFR()
	try
		DFREF outDFR = TestCore(w3d, preFirst, preLast, noNorm, nKeep, nClasses, minSignal, whiten, 256e6); AbortOnRTE
		ShowResults(outDFR); AbortOnRTE
	catch
		printf "RealStackTest stopped: %s\r", GetRTErrMessage()
		variable clearError = GetRTError(1)
	endtry
	SetDataFolder savedDFR
End

static Function/DF TestCore(WAVE w3d, variable preFirst, variable preLast, variable noNorm, variable nKeep, variable nClasses, variable minSignal, variable whiten, variable slabBytes)
	variable nx = DimSize(w3d, 0), ny = DimSize(w3d, 1), nE = DimSize(w3d, 2), nPixels = nx * ny
	variable slabNy = max(1, floor(slabBytes / (8 * nx * nE))), yFirst, first, nr, i, nBad = 0
	printf "\r---- %s: %d x %d x %d, noNorm=%d, denominator layers %d to %d, minSignal=%g, whiten=%d ----\r", GetWavesDataFolder(w3d, 2), nx, ny, nE, noNorm, preFirst, preLast, minSignal, whiten

	DFREF savedDFR = GetDataFolderDFR()
	SetDataFolder GetWavesDataFolderDFR(w3d)
	DFREF outDFR = ATH_DFR#CreateDataFolderGetDFREF(GetDataFolder(1) + UniqueName(CleanupName(NameOfWave(w3d)[0,20] + "_PCA", 0), 11, 0))
	SetDataFolder NewFreeDataFolder()

	// Pixel weights: 1/denominator, or 0 for pixels with a non-finite or zero layer or a low denominator.
	Make/FREE/D/N=(nPixels) rowW = 0, denominator = 1, ones = 1
	Make/FREE/D/N=(nE) allLayers = 1, evenLayers = mod(p, 2) == 0, oddLayers = mod(p, 2) == 1
	for (yFirst = 0; yFirst < ny; yFirst += slabNy)
		WAVE slab = RawSlab(w3d, yFirst, slabNy)
		first = nx * yFirst
		nr = DimSize(slab, 0)
		MatrixOP/FREE bad = sumRows(numType(slab)) + sumRows(equal(slab, 0))
		if (!noNorm)
			Duplicate/FREE/RMD=[][preFirst,preLast] slab, denomLayers
			MatrixOP/FREE rowMeans = sumRows(replaceNaNs(denomLayers, 0)) / numCols(denomLayers)
			denominator[first, first + nr - 1] = rowMeans[p - first][0]
		endif
		rowW[first, first + nr - 1] = (bad[p - first][0] == 0 && denominator[p] > minSignal) ? 1 / denominator[p] : 0
		MatrixOP/FREE counts = sum(greater(bad, 0))
		nBad += counts[0]
	endfor
	Extract/FREE/INDX rowW, validIndex, rowW > 0
	variable nValid = numpnts(validIndex)
	printf "Pixels: %d valid of %d; %d with a non-finite or zero layer\r", nValid, nPixels, nBad

	WAVE vectors = SortedVectors(Scatter(w3d, rowW, allLayers, slabNy))
	WAVE W_eigenValues
	Duplicate/FREE W_eigenValues, values
	variable nComps = min(20, numpnts(values)), lastScree = min(25, numpnts(values) - 1), kElbow = 1, farthest = -1, gap
	Make/FREE/D/N=(numpnts(values)) logValues = ln(max(values[p], values[0] * 1e-14))
	for (i = 1; i < lastScree; i += 1)
		gap = abs(logValues[0] + (logValues[lastScree] - logValues[0]) * i / lastScree - logValues[i])
		if (gap > farthest)
			farthest = gap
			kElbow = i + 1
		endif
	endfor
	nKeep = nKeep < 1 ? kElbow : min(nKeep, nComps)
	nClasses = nClasses < 1 ? max(5, 2 * nKeep) : nClasses
	printf "Log-scree elbow: %d component(s); clustering with %d, K=%d\r", kElbow, nKeep, nClasses

	WAVE flatScores = Scores(w3d, rowW, allLayers, vectors, nComps, slabNy)
	Duplicate/FREE flatScores, scoreImages
	Redimension/E=1/N=(nx,ny,nComps) scoreImages

	// Split-half test: components found independently from even and odd layers, each with its own denominator.
	variable nSplit = min(10, floor(nE / 2))
	WAVE evenW = HalfWeights(w3d, rowW, evenLayers, preFirst, preLast, noNorm, slabNy)
	WAVE oddW = HalfWeights(w3d, rowW, oddLayers, preFirst, preLast, noNorm, slabNy)
	WAVE vectorsEven = SortedVectors(Scatter(w3d, evenW, evenLayers, slabNy))
	WAVE scoresEven = Scores(w3d, evenW, evenLayers, vectorsEven, nSplit, slabNy)
	WAVE vectorsOdd = SortedVectors(Scatter(w3d, oddW, oddLayers, slabNy))
	WAVE scoresOdd = Scores(w3d, oddW, oddLayers, vectorsOdd, nSplit, slabNy)
	Make/FREE/D/N=(nComps) splitValues = NaN
	printf "Comp  fraction  spatial AC  spectral AC  |even-odd r|\r"
	for (i = 0; i < nComps; i += 1)
		MatrixOP/FREE image = layer(scoreImages, i)
		MatrixOP/FREE vector = col(vectors, i)
		if (i < nSplit)
			MatrixOP/FREE scoreE = col(scoresEven, i)
			MatrixOP/FREE scoreO = col(scoresOdd, i)
			splitValues[i] = abs(FiniteCorrelation(scoreE, scoreO))
		endif
		printf "%4d  %8.2e  %10.3f  %11.3f  %12.3f\r", i + 1, values[i] / sum(values), LagCorrelation(image), LagCorrelation(vector), splitValues[i]
	endfor

	// Cluster the centred scores, optionally at unit variance: fit on a sample, then two iterations on all valid pixels.
	Make/FREE/D/N=(nKeep,nValid) rawPop = flatScores[validIndex[q]][p]
	MatrixOP/FREE centred = subtractMean(rawPop, 2)
	MatrixOP/FREE scoreVar = sumRows(magSqr(centred)) / numCols(centred)
	Make/FREE/D/N=(nKeep) scoreWeight = whiten ? 1 / sqrt(scoreVar[p]) : 1
	MatrixOP/FREE pop = scaleRows(centred, scoreWeight)
	SetRandomSeed 0.2468
	variable nSample = min(100000, nValid)
	Make/FREE/D/N=(nSample) picks = min(floor(abs(enoise(nValid))), nValid - 1)
	Make/FREE/D/N=(nKeep,nSample) sampled = pop[p][picks[q]]
	WAVE centres = BestSampleFit(sampled, nClasses)
	KMeans/NCLS=(DimSize(centres, 1))/INIT=2/INW=centres/DIST=2/DEAD=2/OUT=2/TER=1/TERN=2 pop
	WAVE M_KMClasses, W_KMMembers
	variable nFinal = DimSize(M_KMClasses, 1)

	// Renumber labels by descending size.
	Make/FREE/D/N=(nFinal) sizes = M_KMClasses[nKeep][p], oldLabel = p, newLabel = p
	Sort/R sizes, sizes, oldLabel
	Sort oldLabel, newLabel
	Make/FREE/S/N=(nPixels) clusterFlat = NaN
	for (i = 0; i < nValid; i += 1)
		clusterFlat[validIndex[i]] = newLabel[W_KMMembers[i]]
	endfor

	// Cluster spectra are means of the data.
	Make/FREE/D/N=(nE,nFinal) spectraNorm = 0, spectraRaw = 0
	for (yFirst = 0; yFirst < ny; yFirst += slabNy)
		WAVE weighted = WeightedSlab(w3d, rowW, allLayers, yFirst, slabNy)
		WAVE raw = WeightedSlab(w3d, ones, allLayers, yFirst, slabNy)
		first = nx * yFirst
		Make/FREE/D/N=(DimSize(raw, 0),nFinal) members = clusterFlat[first + p] == q
		MatrixOP/FREE sumNorm = weighted^t x members
		MatrixOP/FREE sumRaw = raw^t x members
		spectraNorm += sumNorm
		spectraRaw += sumRaw
	endfor
	spectraNorm /= max(1, sizes[q])
	spectraRaw /= max(1, sizes[q])

	Redimension/E=1/N=(nx,ny) clusterFlat, rowW, denominator
	CopyScales/P w3d, clusterFlat, rowW, denominator, scoreImages
	SetScale/P z, 0, 1, "", scoreImages
	SetScale/P x, DimOffset(w3d, 2), DimDelta(w3d, 2), WaveUnits(w3d, 2), spectraNorm, spectraRaw, vectors
	Duplicate/O scoreImages, outDFR:scores
	Duplicate/O clusterFlat, outDFR:clusters
	Duplicate/O spectraNorm, outDFR:clusterSpectraNorm
	Duplicate/O spectraRaw, outDFR:clusterSpectraRaw
	Duplicate/O denominator, outDFR:denominator
	Duplicate/O vectors, outDFR:loadings
	Duplicate/O values, outDFR:eigenvalues
	Duplicate/O splitValues, outDFR:splitHalf
	WAVE/SDFR=outDFR clustersOut = clusters
	Note clustersOut, "Source: " + GetWavesDataFolder(w3d, 2) + "\nnoNorm=" + num2str(noNorm) + ", preFirst=" + num2str(preFirst) + ", preLast=" + num2str(preLast) + ", minSignal=" + num2str(minSignal) + ", nKeep=" + num2str(nKeep) + ", K=" + num2str(nFinal) + ", whiten=" + num2str(whiten)
	printf "Class fractions: %s\rResults: %s\r", Fractions(sizes, nValid), GetDataFolder(1, outDFR)

	SetDataFolder savedDFR
	return outDFR
End

static Function ShowResults(DFREF outDFR)
	WAVE/SDFR=outDFR scoresOut = scores, clustersOut = clusters, spectraOut = clusterSpectraNorm, eigenOut = eigenvalues
	variable i, nFinal = DimSize(spectraOut, 1)
	string win = ATH_Display#NewImg(scoresOut)
	win = ATH_Display#NewImg(clustersOut)
	ModifyImage/W=$win $NameOfWave(clustersOut), ctab={-0.5, nFinal - 0.5, Rainbow, 0}
	Display eigenOut as "Scree"
	ModifyGraph log(left)=1, mode=4, marker=19
	Display spectraOut[][0] as "Cluster spectra"
	for (i = 1; i < nFinal; i += 1)
		AppendToGraph spectraOut[][i]
	endfor
End

static Function Report(string checkName, variable passed, string detail, variable &failed)
	printf "%s  %s: %s\r", SelectString(passed, "FAIL", "PASS"), checkName, detail
	failed += !passed
End

/// @brief Run the whole test on synthetic data with known phases and spectra; its temporary folder is removed.
static Function KnownAnswerTest()
	DFREF savedDFR = GetDataFolderDFR()
	SetDataFolder root:
	string folder = "root:" + UniqueName("ATH_PCAPhase0Test", 11, 0)
	variable failed = 0, nx = 128, ny = 97, nE = 60
	NewDataFolder/S $folder
	try
		// Four phases, one covering about 1% of the pixels, under uneven brightness.
		Make/FREE/D/N=(nE,4) known = 1 + 0.5 * exp(-((p - 20 - 10 * q) / 4)^2)
		Make/FREE/D/N=(nx,ny) truth = p < 40 ? (q < 30 ? 0 : 1) : 2
		truth[100,110][20,30] = 3
		SetRandomSeed 0.7531
		Make/S/N=(nx,ny,nE) phantom = 100 * (1 + 0.3 * sin(2 * Pi * p / nx) * cos(2 * Pi * q / ny)) * known[r][truth[p][q]] * (1 + gnoise(0.01))
		phantom[5][7][33] = NaN
		phantom[6][8][3] = NaN
		KnownAnswerRun(phantom, truth, known, 0, failed); AbortOnRTE
		KnownAnswerRun(phantom, truth, known, 1, failed); AbortOnRTE
	catch
		printf "FAIL  KnownAnswerTest stopped: %s\r", GetRTErrMessage()
		variable clearError = GetRTError(1)
		failed += 1
	endtry
	SetDataFolder savedDFR
	KillDataFolder/Z $folder
	printf "\rKnownAnswerTest: %d failure(s)\r", failed
End

static Function KnownAnswerRun(WAVE phantom, WAVE truth, WAVE known, variable whiten, variable &failed)
	variable nx = DimSize(phantom, 0), ny = DimSize(phantom, 1), nE = DimSize(phantom, 2), nPixels = nx * ny, i, j, layerIndex
	// The slab size of 7 rows leaves a shorter last slab, so slab joins are tested too.
	DFREF outDFR = TestCore(phantom, 0, 9, 0, 4, 4, 0, whiten, 8 * nx * nE * 7)
	WAVE/SDFR=outDFR clustersOut = clusters, spectraNorm = clusterSpectraNorm, spectraRaw = clusterSpectraRaw
	WAVE/SDFR=outDFR eigenOut = eigenvalues, loadingsOut = loadings, scoresOut = scores, splitOut = splitHalf
	printf "---- Known answers, whiten=%d ----\r", whiten

	// Reference built pixel by pixel, without the slab, reshape or weighting code.
	Make/FREE/D/N=(nPixels,nE) rawFlat = phantom[mod(p, nx)][floor(p / nx)][q]
	MatrixOP/FREE rowTotals = sumRows(rawFlat)
	Make/FREE/D/N=(nPixels) valid = numtype(rowTotals[p][0]) == 0, preAll = 0, preEven = 0
	for (layerIndex = 0; layerIndex < 10; layerIndex += 1)
		preAll += rawFlat[p][layerIndex]
		if (mod(layerIndex, 2) == 0)
			preEven += rawFlat[p][layerIndex]
		endif
	endfor
	Make/FREE/D/N=(nPixels,nE) normFlat = valid[p] ? rawFlat[p][q] * 10 / preAll[p] : 0

	MatrixSVD/DACA/U=1/V=1 normFlat
	WAVE M_VT, W_W
	Make/FREE/D/N=4 valueErr = abs(eigenOut[p] / W_W[p]^2 - 1)
	Report("Eigenvalues match MatrixSVD", WaveMax(valueErr) < 1e-8, "largest relative error " + num2str(WaveMax(valueErr)), failed)
	MatrixOP/FREE overlap = abs(M_VT x loadingsOut)
	Make/FREE/D/N=4 cosines = overlap[p][p]
	Report("Eigenvectors match MatrixSVD", WaveMin(cosines) > 0.999999, "lowest |cos| " + num2str(WaveMin(cosines)), failed)

	MatrixOP/FREE directScores = normFlat x loadingsOut
	Make/FREE/D/N=(nPixels,DimSize(scoresOut, 2)) scoreErr = valid[p] ? abs(scoresOut[mod(p, nx)][floor(p / nx)][q] - directScores[p][q]) : 0
	Report("Score images match direct projection", WaveMax(scoreErr) < 1e-4, "largest error " + num2str(WaveMax(scoreErr)), failed)

	// Component 1 is excluded: the phases barely differ along it, so each half's denominator noise lowers its r.
	Duplicate/FREE/R=[1,3] splitOut, splitSignal
	Duplicate/FREE/R=[4,9] splitOut, splitNoise
	Report("Split-half separates signal from noise", WaveMin(splitSignal) > 0.9 && WaveMax(splitNoise) < 0.5, "components 2-4 at least " + num2str(WaveMin(splitSignal)) + ", noise at most " + num2str(WaveMax(splitNoise)) + ", component 1 " + num2str(splitOut[0]), failed)

	Make/FREE/D/N=(nE) evenLayers = mod(p, 2) == 0
	WAVE evenW = HalfWeights(phantom, valid, evenLayers, 0, 9, 0, 7)
	Make/FREE/D/N=(nPixels) halfErr = valid[p] ? abs(evenW[p] * preEven[p] / 5 - 1) : 0
	Report("Split-half uses its own denominator", WaveMax(halfErr) < 1e-10, "largest relative error " + num2str(WaveMax(halfErr)), failed)

	// Match each known phase to the class holding most of its pixels.
	Make/FREE/D/N=(4,4) confusion = 0
	Make/FREE/D/N=4 classOf = 0
	variable nExcluded = 0, correct = 0, best
	for (i = 0; i < nPixels; i += 1)
		if (numtype(clustersOut[mod(i, nx)][floor(i / nx)]) != 0)
			nExcluded += 1
		else
			confusion[truth[mod(i, nx)][floor(i / nx)]][clustersOut[mod(i, nx)][floor(i / nx)]] += 1
		endif
	endfor
	for (i = 0; i < 4; i += 1)
		best = -1
		for (j = 0; j < 4; j += 1)
			if (confusion[i][j] > best)
				best = confusion[i][j]
				classOf[i] = j
			endif
		endfor
		correct += best
	endfor
	Duplicate/FREE classOf, sortedClasses
	Sort sortedClasses, sortedClasses
	Make/FREE/D/N=4 classMissing = sortedClasses[p] != p
	Report("Bad pixels are excluded", nExcluded == 2, num2str(nExcluded) + " excluded of 2 expected", failed)
	Report("Classes recover the four phases", DimSize(spectraNorm, 1) == 4 && sum(classMissing) == 0 && correct / (nPixels - 2) >= 0.999, num2str(DimSize(spectraNorm, 1)) + " classes, " + num2str(correct / (nPixels - 2)) + " of pixels correct", failed)

	Make/FREE/D/N=(nE,4) normErr = abs(spectraNorm[p][classOf[q]] - known[p][q])
	Report("Normalised spectra match the known spectra", WaveMax(normErr) < 0.01, "largest error " + num2str(WaveMax(normErr)), failed)

	// A raw spectrum averaged directly over each class's labelled pixels; this also tests the class counts.
	Make/FREE/D/N=(nPixels,4) members = clustersOut[mod(p, nx)][floor(p / nx)] == classOf[q]
	MatrixOP/FREE rawFilled = replaceNaNs(rawFlat, 0)
	MatrixOP/FREE rawSums = rawFilled^t x members
	MatrixOP/FREE counts = sumCols(members)
	Make/FREE/D/N=(nE,4) rawErr = abs(spectraRaw[p][classOf[q]] * counts[0][q] / rawSums[p][q] - 1)
	Report("Raw spectra match labels and class counts", WaveMax(rawErr) < 1e-6, "largest relative error " + num2str(WaveMax(rawErr)), failed)
End

static Function/S Fractions(WAVE sizes, variable total)
	string text = ""
	variable i
	for (i = 0; i < numpnts(sizes); i += 1)
		text += num2str(sizes[i] / total) + " "
	endfor
	return text
End
