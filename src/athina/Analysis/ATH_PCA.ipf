#pragma TextEncoding = "UTF-8"
#pragma rtGlobals=3				// Use modern global access method and strict wave access
#pragma DefaultTab={3,20,4}		// Set default tab width in Igor Pro 9 and later
#pragma IgorVersion = 9
#pragma ModuleName = ATH_PCA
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


/// @file ATH_PCA.ipf
/// @brief PCA and k-means clustering of a spectro-microscopy stack (x, y, energy), with checks.
///
/// Part of Athina and loaded with it. There is no menu entry yet: run it from the command line, as
/// shown below. The source wave is only read and results go to a new folder beside it. The synthetic
/// checks are in commit f6285d4.
///
/// ======================================================================================
/// HOW TO USE
/// ======================================================================================
///
/// 1. Nothing to open or #include: ATH_PCA.ipf is loaded with Athina.
///
/// 2. Check the stack. It must be a 3D wave: x and y are pixels, z is the energy (layers).
///    - The energy of each layer is taken from the z-scaling (SetScale/P z ...). If the scan has
///      unevenly spaced energies, z-scaling cannot describe it: pass a 1D wave with one energy per
///      layer as energies=... instead.
///    - Pixels with a NaN, an infinite value or an exact 0 in any layer are left out (alignment padding
///      usually gives zeros; cropping the border first avoids losing those pixels needlessly).
///
/// 3. Choose the pre-edge: layers before the absorption edge, used to normalise each pixel's spectrum
///    (spectrum / mean pre-edge intensity). It must be given; there is no default, because a range that
///    reaches into the edge changes every normalised result. Plot a few spectra first and pick a range
///    that is flat and clearly below the edge onset.
///
/// 4. Display the stack in a graph, bring that graph to the front, and run for example
///      ATH_PCA#RealStackTest(preFromE=845, preToE=849.5)
///    The history shows the run (see "Reading the printout"), and graphs of the score images, classes,
///    pixel stability, scree and class spectra open.
///
/// 5. Before using the classes, check the printout: the split-half column (which components are real),
///    the warnings, and the stability lines. Then look at the class spectra, not only the class map.
///
/// 6. To confirm the code on your Igor installation, run ATH_PCA#KnownAnswerTest(). It builds
///    synthetic stacks with known answers, runs about 80 checks and must end with "0 failure(s)".
///
/// Optional parameters of RealStackTest (all may be combined):
///   preFromE, preToE   pre-edge as an energy range, inclusive, in the stack's energy units
///   preFirst, preLast  pre-edge as layer numbers, 0-based, inclusive (give these or preFromE/preToE)
///   energies           1D wave, one energy per layer, finite and strictly monotonic
///   noNorm=1           no normalisation: PCA of the raw intensities; no pre-edge needed
///   minSignal          leave out pixels whose mean pre-edge intensity is at or below this (default 0);
///                      ignored with noNorm=1
///   nKeep              number of components used for clustering (default: the scree elbow)
///   nClasses           number of k-means classes, K (default: max(5, 2 * nKeep))
///   whiten=1           scale each kept component to unit variance before clustering, so all
///                      components count equally; by default larger components dominate
///   outlierZ           leave out of the clustering pixels whose residual/noise exceeds
///                      median + outlierZ * 1.4826 * MAD (default inf: none). Assumes counting
///                      (Poisson) noise in the raw values, so use it only on raw count data
///   nStability         number of refits for the stability check (default 10; 0 skips it). Each refit
///                      repeats the clustering, which is the slow part of a run. On a 494 x 494 x 235
///                      stack with 4 processor cores, a run took about 11 minutes with 10 refits. Use
///                      nStability=0 while exploring settings and the default (or more) for results you
///                      report
///
/// Examples:
///   ATH_PCA#RealStackTest(preFromE=845, preToE=849.5)
///   ATH_PCA#RealStackTest(preFirst=0, preLast=9)
///   ATH_PCA#RealStackTest(preFromE=845, preToE=849.5, energies=root:E)
///   ATH_PCA#RealStackTest(noNorm=1, nKeep=4, nClasses=8)
///   ATH_PCA#RealStackTest(preFirst=0, preLast=9, nKeep=7, nClasses=14, whiten=1)
///   ATH_PCA#RealStackTest(preFirst=0, preLast=9, minSignal=100)
///   ATH_PCA#RealStackTest(preFirst=0, preLast=9, outlierZ=10)
///   ATH_PCA#RealStackTest(preFirst=0, preLast=9, nStability=20)
///   ATH_PCA#KnownAnswerTest()
///
/// ======================================================================================
/// WHAT THE CODE DOES
/// ======================================================================================
///
/// 1. Each valid pixel's spectrum is divided by its mean pre-edge intensity (unless noNorm=1).
/// 2. PCA: the eigenvectors of X^T X, where X holds the normalised spectra (rows are pixels). The PCA is
///    NOT mean-centred, so component 1 is close to the mean spectrum and carries ~99% of the sum of
///    eigenvalues; the composition differences are in components 2, 3, ...
/// 3. The number of components to keep is suggested by the elbow of the log scree.
/// 4. Split-half test: the PCA is repeated separately on the even and on the odd layers (each with its
///    own pre-edge normalisation), and the score images of the two halves are correlated. Real signal
///    appears in both halves (|r| near 1); noise does not (|r| near 0).
/// 5. The scores of the kept components are centred (and optionally whitened) and clustered by k-means:
///    five k-means++ restarts on a random sample of up to 100000 pixels (drawn with replacement), the
///    lowest within-class sum of squares (WCSS) wins. From its centres, k-means then runs on all pixels
///    until no pixel changes class, so the classes are a true k-means solution: every pixel is in the
///    class whose mean is nearest. The random seed is fixed, so a run is reproducible. The restarts and the
///    final fits run in parallel, one thread per processor core; each has its own seed, so the result is
///    identical to running them one after another (KnownAnswerTest checks this).
///    Note on Igor's KMeans operation: from given starting centres (/INIT=2) its first iteration returns
///    centres that are not the means of their members (the starting centre is added to the class sum).
///    The final fit therefore uses its own Lloyd's algorithm (LloydFit) instead of KMeans.
/// 6. Classes are numbered by size, 0 = largest. Class spectra are the means over each class's pixels.
/// 7. Stability: the clustering is repeated nStability times with other random samples and seeds, and
///    each refit is compared with the reported classes.
///
/// ======================================================================================
/// READING THE PRINTOUT
/// ======================================================================================
///
///   Pixels: ...            how many pixels are used, and why the others are not
///   Pre-edge of valid ...  the spread of the pre-edge intensity. A pixel's weight is 1 / pre-edge, so a
///                          WARNING about dim pixels means they weigh heavily; compare with minSignal set
///   Log-scree elbow        suggested number of components
///   Component table:
///     fraction             eigenvalue / sum of eigenvalues
///     spatial AC           correlation of neighbouring rows in the score image; structure gives high
///                          values, but correlated noise (e.g. from image alignment) also raises it
///     spectral AC          correlation of neighbouring layers in the loading; smooth spectra give high values
///     |even-odd r|         split-half reproducibility (first 10 components). The most reliable signal
///                          test: near 1 = real, near 0 = noise. Component 1 can be low even when real,
///                          because each half's normalisation noise affects it most
///   Outliers               pixels left out by outlierZ (none by default)
///   Sample fit: WCSS       best and worst of the five restarts; a wide range shows the restarts matter.
///                          The same line gives the number of iterations k-means needed on all pixels;
///                          a WARNING appears if it had not converged after 1000
///   Stability ...          adjusted Rand index (ARI) of each refit with the result: 1 = identical classes,
///                          0 = no better than chance
///   Class stability        per class, the mean Jaccard index with its best-matching refit class
///                          (Hennig 2007, Comput. Stat. Data Anal. 52, 258): from 0.85 highly stable,
///                          from 0.75 stable, 0.5 to 0.75 doubtful, below 0.5 the class dissolves.
///                          A WARNING lists how many classes are below 0.75
///   Class fractions        share of the clustered pixels in each class, class 0 first
///
/// ======================================================================================
/// RESULTS: the folder <stack name>_PCA<n> next to the stack
/// ======================================================================================
///
///   scores              3D (x, y, component), x-y scaling of the stack. Layer k is the image of the
///                       projection of each pixel's normalised spectrum on component k + 1 (up to 20
///                       components). NaN where a pixel was not used.
///   loadings            2D (layer, component). Column k is component k + 1, a unit vector over the
///                       layers; the sign is arbitrary. All components are kept.
///   eigenvalues         1D, descending. Eigenvalue k is the sum of squared scores of component k + 1;
///                       divide by their sum for the fraction of the total.
///   splitHalf           1D (component). |r| between the even- and odd-layer score images, for the
///                       first 10 components (NaN beyond).
///   clusters            2D (x, y). Class of each pixel, 0 = largest class; NaN where not clustered
///                       (bad pixel, pre-edge at or below minSignal, or outlier). Its wave note lists
///                       every setting and count of the run (see "Wave note" below).
///   clusterSpectraNorm  2D (layer, class). Mean normalised spectrum of each class (pre-edge = 1 on
///                       average). Column k is class k.
///   clusterSpectraRaw   2D (layer, class). Mean raw spectrum of each class, without normalisation.
///   energies            1D (layer). The energy of each layer used in this run.
///                       The spectra and loadings carry an energy x-scaling only when the energies are
///                       evenly spaced. Otherwise their x is the layer number: plot them against energies,
///                       e.g. Display clusterSpectraNorm[][0] vs energies.
///   denominator         2D (x, y). Mean pre-edge intensity of each pixel (1 everywhere with noNorm=1).
///   residual            2D (x, y). Squared distance of each normalised spectrum from the span of the kept
///                       components: what those components do not describe. NaN where not used.
///   residualRatio       2D (x, y). residual divided by its expected size under counting noise
///                       (the quantity outlierZ tests). Meaningful only for raw count data.
///   outliers            2D (x, y). 1 where a pixel was left out as an outlier, else 0.
///   classJaccard        1D (class). Stability of each class (mean best-match Jaccard index over the
///                       refits; see "Reading the printout"). NaN if nStability=0.
///   stabilityARI        1D (refit). Adjusted Rand index of each refit with the reported classes.
///                       No points if nStability=0.
///   pixelStability      2D (x, y). Fraction of refits that put the pixel in a class standing for its
///                       reported class (each refit class stands for the reported class holding most of
///                       its pixels). Low values mark uncertain class boundaries. NaN where not clustered
///                       or if nStability=0.
///
/// Wave note of clusters: key=value pairs separated by ";", read with NumberByKey/StringByKey(key, note,
/// "=", ";"). Keys: source, noNorm, preFirst, preLast (layers), preFromE, preToE (their energies),
/// energyUnits, evenEnergies, minSignal, valid (pixels used in the PCA), lowSignal (pixels left out by
/// minSignal), dimPixels (valid pixels below 10% of the median pre-edge), elbow, nKeep, K (classes
/// found), whiten, outlierZ, outliers, clustered, seed, sample (k-means sample size), kmeansIterations
/// and kmeansConverged (the final fit on all pixels), refits, ariMedian, ariLowest, unstableClasses.
///
/// ======================================================================================
/// LIMITS TO KEEP IN MIND
/// ======================================================================================
///
/// - k-means classes are a partition of the score space, not proof of distinct phases. Smooth composition
///   gradients are cut into classes too. Check the class stability and the class spectra.
/// - On real data, near-equal partitions can differ substantially; the stability check exists to show
///   this. Report the class stability with any class map that is published.
/// - The elbow and the default K are heuristics. The split-half column and the stability check are the
///   evidence; choose nKeep and nClasses with them.
/// - The split-half test assumes that noise in even and odd layers is independent. Processing that mixes
///   neighbouring layers (smoothing, interpolation along energy) breaks that assumption.

/// @brief Print an error and abort; inside try-catch the abort is caught without a dialog.
static Function Fail(string message)
	print "ATH_PCA error: " + message
	Abort
End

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
	weighted = numtype(weighted[p][q]) == 0 ? weighted[p][q] : 0 // a masked INF pixel gives INF*0 = NaN: zero it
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
	if (noNorm)
		return rowW
	endif
	Duplicate/FREE/R=[preFirst,preLast] colW, preW
	variable nPre = sum(preW), yFirst, first
	if (nPre == 0)
		print "Split-half: a half has no denominator layers, so it shares the full denominator."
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

/// @brief Eigenvectors in columns by descending eigenvalue, each with its largest element positive;
/// W_eigenValues is sorted to match.
static Function/WAVE SortedVectors(WAVE scatterW)
	MatrixEigenV/SYM/EVEC scatterW
	WAVE W_eigenValues, M_eigenVectors
	Redimension/N=(V_npnts) W_eigenValues
	Make/FREE/N=(V_npnts) order = p
	Sort/R W_eigenValues, W_eigenValues, order
	Make/FREE/D/N=(DimSize(scatterW, 0),V_npnts) sorted = M_eigenVectors[p][order[q]]
	// An eigenvector's sign is arbitrary and can flip when the scatter is summed in another order
	// (slab size, threads): make the largest element of each vector positive, so every run agrees.
	variable j
	for (j = 0; j < DimSize(sorted, 1); j += 1)
		MatrixOP/FREE vector = col(sorted, j)
		if (-WaveMin(vector) > WaveMax(vector))
			sorted[][j] = -sorted[p][j]
		endif
	endfor
	return sorted
End

/// @brief Number of components above the knee of the log scree.
///
/// The knee is the eigenvalue lying farthest below the chord from the first eigenvalue to the
/// 26th (or the last). It is the first noise eigenvalue, so the components before it are kept.
static Function ScreeElbow(WAVE values)
	variable lastScree = min(25, numpnts(values) - 1), kElbow = 1, farthest = -inf, gap, i
	Make/FREE/D/N=(numpnts(values)) logValues = ln(max(values[p], values[0] * 1e-14))
	for (i = 1; i < lastScree; i += 1)
		gap = logValues[0] + (logValues[lastScree] - logValues[0]) * i / lastScree - logValues[i]
		if (gap > farthest)
			farthest = gap
			kElbow = i
		endif
	endfor
	return kElbow
End

/// @brief Energy of each layer: the energies wave if given, otherwise the stack's z-scaling.
///
/// A given wave must hold one finite value per layer, strictly increasing or decreasing. When the
/// stack also has a z-scaling and it disagrees by more than half the smallest step, a warning is printed.
static Function/WAVE LayerEnergies(WAVE w3d, WAVE/Z energies)
	variable nE = DimSize(w3d, 2)
	Make/FREE/D/N=(nE) zEnergies = DimOffset(w3d, 2) + p * DimDelta(w3d, 2)
	SetScale d, 0, 0, WaveUnits(w3d, 2), zEnergies
	if (!WaveExists(energies))
		return zEnergies
	endif
	if (numpnts(energies) != nE)
		Fail("the energies wave has " + num2str(numpnts(energies)) + " points but the stack has " + num2str(nE) + " layers.")
	endif
	Make/FREE/D/N=(nE) given = energies[p]
	SetScale d, 0, 0, WaveUnits(energies, -1), given
	Make/FREE/D/N=(max(nE - 1, 1)) steps = given[min(p + 1, nE - 1)] - given[p]
	if (numtype(sum(given)) != 0 || !(WaveMin(steps) > 0 || WaveMax(steps) < 0))
		Fail("the energies must be finite and strictly increasing or decreasing.")
	endif
	if (DimDelta(w3d, 2) != 1 || DimOffset(w3d, 2) != 0)
		MatrixOP/FREE difference = maxVal(abs(zEnergies - given))
		MatrixOP/FREE smallestStep = minVal(abs(steps))
		if (difference[0] > 0.5 * smallestStep[0])
			printf "WARNING: the stack's z-scaling differs from the energies wave by up to %g; the energies wave is used.\r", difference[0]
		endif
	endif
	return given
End

/// @brief First and last layer whose energy lies between fromE and toE, in either order and inclusive; NaN if none.
static Function [variable firstLayer, variable lastLayer] LayersInEnergyRange(WAVE energies, variable fromE, variable toE)
	Extract/FREE/INDX energies, inRange, energies >= min(fromE, toE) && energies <= max(fromE, toE)
	if (numpnts(inRange) == 0)
		return [NaN, NaN]
	endif
	return [WaveMin(inRange), WaveMax(inRange)]
End

/// @brief Pre-edge layers from layer numbers or from an energy range (NaN where not given).
///
/// Exactly one of the two forms must be given unless noNorm, which needs no pre-edge.
static Function [variable firstLayer, variable lastLayer] ResolvePreEdge(WAVE energies, variable noNorm, variable preFirst, variable preLast, variable preFromE, variable preToE)
	variable byLayer = numtype(preFirst) == 0 || numtype(preLast) == 0
	variable byEnergy = numtype(preFromE) == 0 || numtype(preToE) == 0
	if (noNorm)
		return [NaN, NaN]
	endif
	if (byLayer && byEnergy)
		Fail("give the pre-edge either as layers (preFirst, preLast) or as energies (preFromE, preToE), not both.")
	endif
	if (byEnergy)
		if (numtype(preFromE) != 0 || numtype(preToE) != 0)
			Fail("give both preFromE and preToE.")
		endif
		[firstLayer, lastLayer] = LayersInEnergyRange(energies, preFromE, preToE)
		if (numtype(firstLayer) != 0)
			Fail("no layer has an energy between " + num2str(preFromE) + " and " + num2str(preToE) + ".")
		endif
		return [firstLayer, lastLayer]
	endif
	if (byLayer)
		if (numtype(preFirst) != 0 || numtype(preLast) != 0)
			Fail("give both preFirst and preLast.")
		endif
		return [preFirst, preLast]
	endif
	Fail("give the pre-edge, e.g. preFromE=845, preToE=849.5 in the stack's energy units, or preFirst=0, preLast=9 as layers. There is no default, because a pre-edge that reaches into the edge changes every normalised result.")
	return [NaN, NaN]
End

/// @brief Whether the energies are evenly spaced to within 1e-6 of the mean step.
static Function EvenlySpaced(WAVE energies)
	variable n = numpnts(energies), meanStep, i
	if (n < 3)
		return 1
	endif
	meanStep = (energies[n - 1] - energies[0]) / (n - 1)
	for (i = 0; i < n - 1; i += 1)
		if (abs(energies[i + 1] - energies[i] - meanStep) > 1e-6 * abs(meanStep))
			return 0
		endif
	endfor
	return 1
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

/// @brief Squared distance of each pixel from the span of the first nKeep components; NaN at excluded pixels.
///
/// Both terms are formed in double precision per slab, so the difference does not lose the residual.
static Function/WAVE Residuals(WAVE w3d, WAVE rowW, WAVE colW, WAVE vectors, variable nKeep, variable slabNy)
	variable yFirst, first
	Duplicate/FREE/RMD=[][0,nKeep - 1] vectors, kept
	Make/FREE/D/N=(numpnts(rowW)) residual
	for (yFirst = 0; yFirst < DimSize(w3d, 1); yFirst += slabNy)
		WAVE weighted = WeightedSlab(w3d, rowW, colW, yFirst, slabNy)
		MatrixOP/FREE slabScores = weighted x kept
		MatrixOP/FREE slabResidual = sumRows(magSqr(weighted)) - sumRows(magSqr(slabScores))
		first = DimSize(w3d, 0) * yFirst
		residual[first, first + DimSize(weighted, 0) - 1] = slabResidual[p - first][0]
	endfor
	residual = rowW[p] > 0 ? residual[p] : NaN
	return residual
End

/// @brief Expected counting-noise size of each pixel's residual: rowW^2 times its mean raw intensity.
///
/// Under Poisson noise a layer's variance equals its counts, and weighting by rowW scales it by rowW^2,
/// so the residual of a pixel with nothing but noise is about proportional to this. This holds only for
/// raw counts; for processed or interpolated stacks the ratio is approximate, which is why outlier
/// exclusion is off by default. NaN at excluded pixels.
static Function/WAVE NoiseScale(WAVE w3d, WAVE rowW, variable slabNy)
	variable yFirst, first
	Make/FREE/D/N=(numpnts(rowW)) scale
	for (yFirst = 0; yFirst < DimSize(w3d, 1); yFirst += slabNy)
		WAVE slab = RawSlab(w3d, yFirst, slabNy)
		MatrixOP/FREE slabMeans = sumRows(replaceNaNs(slab, 0)) / numCols(slab)
		first = DimSize(w3d, 0) * yFirst
		scale[first, first + DimSize(slab, 0) - 1] = slabMeans[p - first][0]
	endfor
	scale = rowW[p] > 0 && scale[p] > 0 ? rowW[p]^2 * scale[p] : NaN
	return scale
End

/// @brief Outlier flags: score above median + outlierZ * 1.4826 * MAD of the valid pixels' scores; none if outlierZ is inf.
///
/// The score is the residual divided by NoiseScale, so dim pixels are not flagged for their larger noise.
/// A rare phase spanned by the kept components keeps a small residual and is not flagged;
/// a spike, hot pixel or alignment artefact leaves most of its deviation outside that span.
static Function/WAVE ResidualOutliers(WAVE residual, variable outlierZ, variable &limit)
	if (numtype(outlierZ) == 1 && outlierZ > 0)
		limit = inf
		Make/FREE/D/N=(numpnts(residual)) noFlags = 0
		return noFlags
	endif
	Extract/FREE residual, finiteResidual, numtype(residual) == 0
	variable centre = StatsMedian(finiteResidual)
	MatrixOP/FREE deviation = abs(finiteResidual - centre)
	limit = centre + outlierZ * 1.4826 * StatsMedian(deviation)
	Make/FREE/D/N=(numpnts(residual)) outliers = numtype(residual[p]) == 0 && residual[p] > limit
	return outliers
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
ThreadSafe static Function/WAVE KMeansPlusPlus(WAVE pop, variable nClasses, variable seed)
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

/// @brief Serial reference for BestRestarts: five k-means++ restarts (seeds seedBase + 1 to seedBase + 5)
/// on a sample, one after another; returns the lowest-WCSS centres. Used by the tests only.
static Function/WAVE BestSampleFit(WAVE sampled, variable nClasses, variable seedBase, variable &wcssMin, variable &wcssMax)
	variable seed, wcss
	wcssMin = inf
	wcssMax = -inf
	for (seed = seedBase + 1; seed <= seedBase + 5; seed += 1)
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
	return best
End

/// @brief One k-means++ restart on a sample; runs in a preemptive thread started by BestRestarts.
///
/// Writes the restart's centres into layer job of centresOut, its number of classes into nOut[job] and
/// its within-class sum of squares into wcssOut[job]. Each job writes only its own entries, so jobs can
/// run at the same time. KMeansPlusPlus seeds the random number generator of the thread running it, so
/// the result does not depend on the thread (the tests check this against the serial BestSampleFit).
ThreadSafe static Function RestartWorker(WAVE sampled, variable nClasses, variable seed, WAVE centresOut, WAVE nOut, WAVE wcssOut, variable job)
	WAVE starts = KMeansPlusPlus(sampled, nClasses, seed)
	KMeans/NCLS=(nClasses)/INIT=2/INW=starts/DIST=2/DEAD=2/OUT=2/TER=2/TERN=1 sampled
	WAVE M_KMClasses, W_KMMembers
	Make/FREE/D/N=(DimSize(sampled, 0),DimSize(sampled, 1)) resid = (sampled[p][q] - M_KMClasses[p][W_KMMembers[q]])^2
	variable nFound = DimSize(M_KMClasses, 1)
	centresOut[][0, nFound - 1][job] = M_KMClasses[p][q]
	nOut[job] = nFound
	wcssOut[job] = sum(resid)
	return 0
End

/// @brief Five k-means++ restarts per sample (seeds 5 * replicate + 1 to 5 * replicate + 5), run in parallel threads.
///
/// samples[i] is the sample of replicate replicates[i]. Returns, per sample, the centres of the restart with
/// the lowest WCSS (the first such restart in seed order, as the serial BestSampleFit chooses), and fills
/// wcssMin and wcssMax per sample. Uses one thread per processor core.
static Function/WAVE BestRestarts(WAVE/WAVE samples, WAVE replicates, variable nClasses, WAVE wcssMin, WAVE wcssMax)
	variable nSamples = numpnts(samples), nJobs = 5 * nSamples, job, threadIndex, i, s, bestJob, released
	WAVE firstSample = samples[0]
	variable nComponents = DimSize(firstSample, 0)
	Make/FREE/D/N=(nComponents, nClasses, nJobs) centresOut = NaN
	Make/FREE/D/N=(nJobs) nOut = 0, wcssOut = NaN
	variable tg = ThreadGroupCreate(max(1, min(ThreadProcessorCount, nJobs)))
	for (job = 0; job < nJobs; job += 1)
		do
			threadIndex = ThreadGroupWait(tg, -2) - 1
			if (threadIndex < 0)
				Sleep/S 0.01
			endif
		while (threadIndex < 0)
		i = floor(job / 5)
		WAVE jobSample = samples[i]
		ThreadStart tg, threadIndex, RestartWorker(jobSample, nClasses, 5 * replicates[i] + mod(job, 5) + 1, centresOut, nOut, wcssOut, job)
	endfor
	do
	while (ThreadGroupWait(tg, 100) != 0)
	released = ThreadGroupRelease(tg)

	Redimension/D/N=(nSamples) wcssMin, wcssMax
	Make/FREE/WAVE/N=(nSamples) best
	for (i = 0; i < nSamples; i += 1)
		bestJob = -1
		wcssMin[i] = inf
		wcssMax[i] = -inf
		for (s = 0; s < 5; s += 1)
			job = 5 * i + s
			if (numtype(wcssOut[job]) != 0 || nOut[job] < 1)
				Fail("k-means restart " + num2str(s + 1) + " of replicate " + num2str(replicates[i]) + " did not finish.")
			endif
			wcssMax[i] = max(wcssMax[i], wcssOut[job])
			if (wcssOut[job] < wcssMin[i])
				wcssMin[i] = wcssOut[job]
				bestJob = job
			endif
		endfor
		Duplicate/FREE/RMD=[][0, nOut[bestJob] - 1][bestJob, bestJob] centresOut, chosen
		Redimension/N=(nComponents, nOut[bestJob]) chosen
		best[i] = chosen
	endfor
	return best
End

/// @brief Random sample of pop's members (columns), drawn with replacement; replicate sets the seed.
static Function/WAVE ReplicateSample(WAVE pop, variable replicate)
	variable nMembers = DimSize(pop, 1), nSample = min(100000, nMembers)
	SetRandomSeed mod(0.2468 + 0.1317 * replicate, 1)
	Make/FREE/D/N=(nSample) picks = min(floor(abs(enoise(nMembers))), nMembers - 1)
	Make/FREE/D/N=(DimSize(pop, 0),nSample) sampled = pop[p][picks[q]]
	return sampled
End

/// @brief Lloyd's k-means on all members of pop (columns) from the given centres: assign each member to its
/// nearest centre (the lowest class number on a tie), move each centre to the mean of its members (an empty
/// class keeps its centre), and repeat until no member changes class or maxIterations passes are done.
///
/// Returns the classes. iterations receives the number of passes, including the last one, which changed
/// nothing, and converged whether that last pass was reached. The KMeans operation is not used here: from
/// given starting centres (/INIT=2), its first iteration returns centres that are not the means of their
/// members (the starting centre is added to the class sum), so repeated single iterations never converge.
ThreadSafe static Function/WAVE LloydFit(WAVE pop, WAVE centres, variable maxIterations, variable &iterations, variable &converged)
	variable nMembers = DimSize(pop, 1), nCentres = DimSize(centres, 1), k, changed
	Duplicate/FREE centres, current
	Make/FREE/D/N=(nMembers) labels = -1, nearestLabel, nearestDist
	iterations = 0
	do
		nearestDist = inf
		for (k = 0; k < nCentres; k += 1)
			MatrixOP/FREE centreK = col(current, k)
			MatrixOP/FREE dist2 = (sumCols(magSqr(pop - colRepeat(centreK, nMembers))))^t
			nearestLabel = dist2[p][0] < nearestDist[p] ? k : nearestLabel[p]
			nearestDist = min(nearestDist[p], dist2[p][0])
		endfor
		MatrixOP/FREE same = sum(equal(nearestLabel, labels))
		changed = same[0] != nMembers
		labels = nearestLabel[p]
		Make/FREE/D/N=(nMembers, nCentres) oneHot = labels[p] == q
		MatrixOP/FREE sums = pop x oneHot
		MatrixOP/FREE counts = sumCols(oneHot)
		current = counts[0][q] > 0 ? sums[p][q] / counts[0][q] : current[p][q]
		iterations += 1
	while (changed && iterations < maxIterations)
	converged = !changed
	return labels
End

/// @brief LloydFit on all members of pop; runs in a preemptive thread started by ConvergeAll.
///
/// Writes the classes into column `column` of labelsOut and the number of passes into
/// iterationsOut[column], negated if maxIterations was reached before convergence.
ThreadSafe static Function ConvergeWorker(WAVE pop, WAVE centres, WAVE labelsOut, WAVE iterationsOut, variable column, variable maxIterations)
	variable iterations, converged
	WAVE labels = LloydFit(pop, centres, maxIterations, iterations, converged)
	labelsOut[][column] = labels[p]
	iterationsOut[column] = converged ? iterations : -iterations
	return 0
End

/// @brief Converge k-means on all members of pop from each set of starting centres, in parallel threads.
///
/// Returns the classes, one column per set of centres. iterations receives each fit's iteration count;
/// a warning is printed for any fit that had not converged after 1000 iterations.
static Function/WAVE ConvergeAll(WAVE pop, WAVE/WAVE startCentres, WAVE iterations)
	variable nFits = numpnts(startCentres), fit, threadIndex, released, maxIterations = 1000
	Make/FREE/D/N=(DimSize(pop, 1), nFits) labelsOut = NaN
	Redimension/D/N=(nFits) iterations
	iterations = NaN
	variable tg = ThreadGroupCreate(max(1, min(ThreadProcessorCount, nFits)))
	for (fit = 0; fit < nFits; fit += 1)
		do
			threadIndex = ThreadGroupWait(tg, -2) - 1
			if (threadIndex < 0)
				Sleep/S 0.01
			endif
		while (threadIndex < 0)
		WAVE fitCentres = startCentres[fit]
		ThreadStart tg, threadIndex, ConvergeWorker(pop, fitCentres, labelsOut, iterations, fit, maxIterations)
	endfor
	do
	while (ThreadGroupWait(tg, 100) != 0)
	released = ThreadGroupRelease(tg)
	if (numtype(sum(iterations)) != 0)
		Fail("a k-means fit on all pixels did not finish.")
	endif
	Extract/FREE iterations, notConverged, iterations < 0
	if (numpnts(notConverged) > 0)
		printf "WARNING: %d k-means fit(s) on all pixels had not converged after %d iterations; their classes may still change.\r", numpnts(notConverged), maxIterations
	endif
	return labelsOut
End

/// @brief Clusterings of pop (rows are components, columns are members), one per replicate: five k-means++
/// restarts on the replicate's random sample, then k-means on all members until no member changes class.
///
/// All restarts, then all final fits, run in parallel. Returns the classes, one column per replicate;
/// wcssMin and wcssMax describe each replicate's restarts and iterations its final fit.
static Function/WAVE FitReplicates(WAVE pop, variable nClasses, WAVE replicates, WAVE wcssMin, WAVE wcssMax, WAVE iterations, variable &nSample)
	variable i, nReplicates = numpnts(replicates)
	Make/FREE/WAVE/N=(nReplicates) samples
	for (i = 0; i < nReplicates; i += 1)
		samples[i] = ReplicateSample(pop, replicates[i])
	endfor
	WAVE/WAVE best = BestRestarts(samples, replicates, nClasses, wcssMin, wcssMax)
	WAVE firstSample = samples[0]
	nSample = DimSize(firstSample, 1)
	return ConvergeAll(pop, best, iterations)
End

/// @brief One clustering of pop (see FitReplicates); replicate 0 is the reported result. Returns each member's class.
static Function/WAVE FitClasses(WAVE pop, variable nClasses, variable replicate, variable &nSample, variable &wcssMin, variable &wcssMax)
	Make/FREE/D/N=1 replicates = replicate, mins, maxs, iterations
	WAVE labelsOut = FitReplicates(pop, nClasses, replicates, mins, maxs, iterations, nSample)
	wcssMin = mins[0]
	wcssMax = maxs[0]
	Make/FREE/D/N=(DimSize(labelsOut, 0)) labels = labelsOut[p][0]
	return labels
End

/// @brief Counts of each pair of labels: rows are reference classes 0 to nRef - 1, columns are classes 0 to nOther - 1.
static Function/WAVE Contingency(WAVE refLabels, variable nRef, WAVE otherLabels, variable nOther)
	Make/FREE/D/N=(numpnts(refLabels)) combined = refLabels[p] + nRef * otherLabels[p]
	Make/FREE/D/N=(nRef * nOther) pairCounts
	Histogram/B={-0.5, 1, nRef * nOther} combined, pairCounts
	Redimension/D/N=(nRef, nOther) pairCounts
	return pairCounts
End

/// @brief Adjusted Rand index (Hubert and Arabie 1985) of the two labellings behind a contingency table.
static Function AdjustedRandIndex(WAVE pairCounts)
	MatrixOP/FREE rowTotals = sumRows(pairCounts)
	MatrixOP/FREE colTotals = sumCols(pairCounts)
	MatrixOP/FREE pairsInCells = sum(pairCounts * (pairCounts - 1)) / 2
	MatrixOP/FREE pairsInRows = sum(rowTotals * (rowTotals - 1)) / 2
	MatrixOP/FREE pairsInCols = sum(colTotals * (colTotals - 1)) / 2
	variable n = sum(pairCounts)
	variable expected = pairsInRows[0] * pairsInCols[0] / (n * (n - 1) / 2)
	variable highest = (pairsInRows[0] + pairsInCols[0]) / 2
	return (pairsInCells[0] - expected) / (highest - expected)
End

/// @brief For each reference class (row), the Jaccard index of its best-matching class in the other labelling.
static Function/WAVE BestJaccard(WAVE pairCounts)
	variable k
	MatrixOP/FREE rowTotals = sumRows(pairCounts)
	MatrixOP/FREE colTotals = sumCols(pairCounts)
	Make/FREE/D/N=(DimSize(pairCounts, 0), DimSize(pairCounts, 1)) jaccard = pairCounts[p][q] / (rowTotals[p][0] + colTotals[0][q] - pairCounts[p][q])
	Make/FREE/D/N=(DimSize(pairCounts, 0)) bestMatch
	for (k = 0; k < DimSize(pairCounts, 0); k += 1)
		MatrixOP/FREE rowK = row(jaccard, k)
		bestMatch[k] = WaveMax(rowK)
	endfor
	return bestMatch
End

/// @brief Refit the classes nReplicates times from other samples and seeds and compare each refit with refLabels.
///
/// See CompareRefits for what is returned.
static Function/WAVE ClassStability(WAVE pop, WAVE refLabels, variable nRef, variable nClasses, variable nReplicates, WAVE ariValues, WAVE pixelAgreement)
	variable nSample
	Make/FREE/D/N=(nReplicates) replicates = p + 1, mins, maxs, iterations
	WAVE refitLabels = FitReplicates(pop, nClasses, replicates, mins, maxs, iterations, nSample)
	return CompareRefits(refLabels, nRef, refitLabels, ariValues, pixelAgreement)
End

/// @brief Compare each refit (a column of refitLabels) with refLabels.
///
/// Returns each reference class's best-match Jaccard index averaged over refits. ariValues receives the
/// adjusted Rand index of each refit, and pixelAgreement, per member, the fraction of refits that put it
/// in a class whose members mostly belong to its reference class.
static Function/WAVE CompareRefits(WAVE refLabels, variable nRef, WAVE refitLabels, WAVE ariValues, WAVE pixelAgreement)
	variable replicate, j, nOther, nReplicates = DimSize(refitLabels, 1)
	Make/FREE/D/N=(nRef) jaccardMean = 0
	Redimension/D/N=(nReplicates) ariValues
	Redimension/D/N=(numpnts(refLabels)) pixelAgreement
	pixelAgreement = 0
	for (replicate = 1; replicate <= nReplicates; replicate += 1)
		Make/FREE/D/N=(numpnts(refLabels)) otherLabels = refitLabels[p][replicate - 1]
		nOther = WaveMax(otherLabels) + 1
		WAVE pairCounts = Contingency(refLabels, nRef, otherLabels, nOther)
		ariValues[replicate - 1] = AdjustedRandIndex(pairCounts)
		WAVE bestMatch = BestJaccard(pairCounts)
		jaccardMean += bestMatch[p] / nReplicates
		// Each refit class stands for the reference class holding most of its members.
		Make/FREE/D/N=(nOther) standsFor
		for (j = 0; j < nOther; j += 1)
			MatrixOP/FREE columnJ = col(pairCounts, j)
			WaveStats/Q/M=1 columnJ
			standsFor[j] = V_maxRowLoc
		endfor
		pixelAgreement += (standsFor[otherLabels[p]] == refLabels[p]) / nReplicates
	endfor
	return jaccardMean
End

static Function RealStackTest([variable preFirst, variable preLast, variable preFromE, variable preToE, WAVE energies, variable noNorm, variable nKeep, variable nClasses, variable minSignal, variable whiten, variable outlierZ, variable nStability])
	WAVE/Z w3d = ATH_Graph#TopImageToWaveRef()
	if (!WaveExists(w3d) || WaveDims(w3d) != 3)
		print "RealStackTest: bring a graph showing a 3D wave to the front."
		return -1
	endif
	preFirst = ParamIsDefault(preFirst) ? NaN : preFirst
	preLast = ParamIsDefault(preLast) ? NaN : preLast
	preFromE = ParamIsDefault(preFromE) ? NaN : preFromE
	preToE = ParamIsDefault(preToE) ? NaN : preToE
	outlierZ = ParamIsDefault(outlierZ) ? inf : outlierZ
	nStability = ParamIsDefault(nStability) ? 10 : nStability
	DFREF savedDFR = GetDataFolderDFR()
	try
		WAVE layerE = LayerEnergies(w3d, energies); AbortOnRTE
		[preFirst, preLast] = ResolvePreEdge(layerE, noNorm, preFirst, preLast, preFromE, preToE); AbortOnRTE
		DFREF outDFR = TestCore(w3d, layerE, preFirst, preLast, noNorm, nKeep, nClasses, minSignal, whiten, outlierZ, 256e6, nStability=nStability); AbortOnRTE
		ShowResults(outDFR); AbortOnRTE
	catch
		string message = GetRTErrMessage()
		variable clearError = GetRTError(1)
		printf "RealStackTest stopped%s\r", SelectString(strlen(message) > 0, ".", ": " + message)
	endtry
	SetDataFolder savedDFR
End

/// @brief PCA, split-half test and clustering of one stack; returns the folder holding the results.
///
/// energies holds one energy per layer (see LayerEnergies). preFirst and preLast are layer numbers and
/// are ignored with noNorm. minSignal applies to the pre-edge mean and is ignored with noNorm. nStability
/// refits measure how reproducible the classes are (0, the default, skips it). Results carry a note of
/// key=value pairs separated by ";".
static Function/DF TestCore(WAVE w3d, WAVE energies, variable preFirst, variable preLast, variable noNorm, variable nKeep, variable nClasses, variable minSignal, variable whiten, variable outlierZ, variable slabBytes, [variable nStability])
	nStability = ParamIsDefault(nStability) ? 0 : max(0, round(nStability))
	variable nx = DimSize(w3d, 0), ny = DimSize(w3d, 1), nE = DimSize(w3d, 2), nPixels = nx * ny
	variable slabNy = max(1, floor(slabBytes / (8 * nx * nE))), yFirst, first, nr, i, nBad = 0, nLow = 0, nDim = 0
	variable minSignalGiven = minSignal, preE0 = NaN, preE1 = NaN
	string units = SelectString(strlen(WaveUnits(energies, -1)) > 0, WaveUnits(w3d, 2), WaveUnits(energies, -1))
	if (numpnts(energies) != nE)
		Fail("the energies have " + num2str(numpnts(energies)) + " points but the stack has " + num2str(nE) + " layers.")
	endif
	if (!noNorm && !(preFirst >= 0 && preFirst <= preLast && preLast <= nE - 1 && preFirst == round(preFirst) && preLast == round(preLast)))
		Fail("the pre-edge layers " + num2str(preFirst) + " to " + num2str(preLast) + " are not whole layers within 0 to " + num2str(nE - 1) + ".")
	endif
	printf "\r---- %s: %d x %d x %d, noNorm=%d, minSignal=%g, whiten=%d, outlierZ=%g ----\r", GetWavesDataFolder(w3d, 2), nx, ny, nE, noNorm, minSignal, whiten, outlierZ
	if (noNorm)
		preFirst = NaN
		preLast = NaN
		if (minSignal != 0)
			print "Note: minSignal applies to the pre-edge and is ignored with noNorm=1."
		endif
		minSignal = -inf
	else
		preE0 = energies[preFirst]
		preE1 = energies[preLast]
		printf "Pre-edge: layers %d to %d, %g to %g %s\r", preFirst, preLast, preE0, preE1, units
	endif

	DFREF savedDFR = GetDataFolderDFR()
	SetDataFolder GetWavesDataFolderDFR(w3d)
	DFREF outDFR = ATH_DFR#CreateDataFolderGetDFREF(GetDataFolder(1) + UniqueName(CleanupName(NameOfWave(w3d)[0,20] + "_PCA", 0), 11, 0))
	SetDataFolder NewFreeDataFolder()

	// Pixel weights: 1/denominator, or 0 for pixels with a non-finite or zero layer or a pre-edge at or below minSignal.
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
		Make/FREE/D/N=(nr) lowSignal = bad[p][0] == 0 && !(denominator[first + p] > minSignal)
		nLow += sum(lowSignal)
		MatrixOP/FREE counts = sum(greater(bad, 0))
		nBad += counts[0]
	endfor
	Extract/FREE/INDX rowW, validIndex, rowW > 0
	variable nValid = numpnts(validIndex)
	printf "Pixels: %d valid of %d; %d with a non-finite or zero layer; %d with a pre-edge at or below minSignal\r", nValid, nPixels, nBad, nLow
	if (nValid < 2)
		SetDataFolder savedDFR
		KillDataFolder/Z outDFR
		Fail("fewer than two valid pixels.")
	endif

	// A pixel's weight is 1/pre-edge, so dim pixels count for more in the normalised PCA.
	if (!noNorm)
		Extract/FREE denominator, validDen, rowW > 0
		variable medianDen = StatsMedian(validDen)
		Extract/FREE validDen, dimDen, validDen < 0.1 * medianDen
		nDim = numpnts(dimDen)
		printf "Pre-edge of valid pixels: median %.4g, lowest %.4g; %d pixel(s) below 10%% of the median, each weighted over 10x the median pixel\r", medianDen, WaveMin(validDen), nDim
		if (nDim > 0)
			print "WARNING: dim pixels weigh heavily in the normalised PCA; compare with a run that sets minSignal."
		endif
	endif

	WAVE vectors = SortedVectors(Scatter(w3d, rowW, allLayers, slabNy))
	WAVE W_eigenValues
	Duplicate/FREE W_eigenValues, values
	variable nComps = min(20, numpnts(values)), kElbow = ScreeElbow(values)
	nKeep = nKeep < 1 ? min(kElbow, nComps) : min(nKeep, nComps) // only nComps score columns exist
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
	variable jSplit, absR
	printf "Comp  fraction  spatial AC  spectral AC  |even-odd r|\r"
	for (i = 0; i < nComps; i += 1)
		MatrixOP/FREE image = layer(scoreImages, i)
		MatrixOP/FREE vector = col(vectors, i)
		if (i < nSplit)
			// Each half orders its components by its own eigenvalues, so close components can swap:
			// take the best match among the odd-half components
			MatrixOP/FREE scoreE = col(scoresEven, i)
			splitValues[i] = 0
			for (jSplit = 0; jSplit < nSplit; jSplit += 1)
				MatrixOP/FREE scoreO = col(scoresOdd, jSplit)
				absR = abs(FiniteCorrelation(scoreE, scoreO))
				splitValues[i] = absR > splitValues[i] ? absR : splitValues[i]
			endfor
		endif
		printf "%4d  %8.2e  %10.3f  %11.3f  %12.3f\r", i + 1, values[i] / sum(values), LagCorrelation(image), LagCorrelation(vector), splitValues[i]
	endfor

	// Outliers: pixels far outside the span of the kept components can be left out of the clustering.
	variable residualLimit
	WAVE residual = Residuals(w3d, rowW, allLayers, vectors, nKeep, slabNy)
	WAVE noise = NoiseScale(w3d, rowW, slabNy)
	MatrixOP/FREE residualRatio = residual / noise
	WAVE outliers = ResidualOutliers(residualRatio, outlierZ, residualLimit)
	Make/FREE/D/N=(nPixels) clusterable = rowW[p] > 0 && !outliers[p]
	Extract/FREE/INDX clusterable, clusterIndex, clusterable > 0
	variable nClustered = numpnts(clusterIndex)
	if (numtype(residualLimit) == 1)
		print "Outliers: none left out of the clustering (outlierZ=inf)"
	else
		printf "Outliers: %d pixel(s) with residual/noise above %.4g (median %.4g) left out of the clustering\r", nValid - nClustered, residualLimit, median(residualRatio) // median() skips the NaN of excluded pixels
	endif
	if (nClustered < nClasses)
		SetDataFolder savedDFR
		KillDataFolder/Z outDFR
		Fail("only " + num2str(nClustered) + " pixel(s) to cluster into " + num2str(nClasses) + " classes.")
	endif

	// Cluster the centred scores, optionally at unit variance: restarts on a sample, then k-means on all
	// clustered pixels until no pixel changes class. Replicate 0 is the result; replicates 1 to nStability
	// are the refits of the stability check, fitted in the same parallel batch.
	Make/FREE/D/N=(nKeep,nClustered) rawPop = flatScores[clusterIndex[q]][p]
	MatrixOP/FREE centred = subtractMean(rawPop, 2)
	MatrixOP/FREE scoreVar = sumRows(magSqr(centred)) / numCols(centred)
	Make/FREE/D/N=(nKeep) scoreWeight = whiten ? 1 / sqrt(scoreVar[p]) : 1
	MatrixOP/FREE pop = scaleRows(centred, scoreWeight)
	variable nSample
	Make/FREE/D/N=(1 + nStability) fitReplicateIDs = p, wcssMins, wcssMaxs, fitIterations
	WAVE allLabels = FitReplicates(pop, nClasses, fitReplicateIDs, wcssMins, wcssMaxs, fitIterations, nSample)
	variable finalIterations = abs(fitIterations[0])
	printf "Sample fit: WCSS %.7g to %.7g over 5 restarts; k-means on all pixels %s after %d iteration(s)\r", wcssMins[0], wcssMaxs[0], SelectString(fitIterations[0] > 0, "had NOT converged", "converged"), finalIterations
	Make/FREE/D/N=(nClustered) fitLabels = allLabels[p][0]
	variable nFinal = nClasses
	if (WaveMin(fitLabels) < 0 || WaveMax(fitLabels) > nFinal - 1)
		SetDataFolder savedDFR
		KillDataFolder/Z outDFR
		Fail("k-means returned class labels outside 0 to " + num2str(nFinal - 1) + ".")
	endif

	// Renumber labels by descending size.
	Make/FREE/D/N=(nFinal) sizes = 0, oldLabel = p, newLabel = p
	for (i = 0; i < nClustered; i += 1)
		sizes[fitLabels[i]] += 1
	endfor
	Sort/R sizes, sizes, oldLabel
	Sort oldLabel, newLabel
	Make/FREE/D/N=(nClustered) refLabels = newLabel[fitLabels[p]]
	Make/FREE/S/N=(nPixels) clusterFlat = NaN
	for (i = 0; i < nClustered; i += 1)
		clusterFlat[clusterIndex[i]] = refLabels[i]
	endfor

	// Stability: refit from other samples and k-means++ seeds, and compare each refit with this result.
	variable ariMedian = NaN, ariLowest = NaN, nUnstable = 0
	Make/FREE/D/N=(nFinal) stabilityByClass = NaN
	Make/FREE/D/N=0 stabilityARI
	Make/FREE/D/N=(nPixels) pixelStability = NaN
	if (nStability > 0)
		Make/FREE/D/N=(nClustered) agreement
		Duplicate/FREE/RMD=[][1, nStability] allLabels, refitLabels
		WAVE jaccardMean = CompareRefits(refLabels, nFinal, refitLabels, stabilityARI, agreement)
		stabilityByClass = jaccardMean[p]
		for (i = 0; i < nClustered; i += 1)
			pixelStability[clusterIndex[i]] = agreement[i]
		endfor
		ariMedian = StatsMedian(stabilityARI)
		ariLowest = WaveMin(stabilityARI)
		Extract/FREE stabilityByClass, unstable, stabilityByClass < 0.75
		nUnstable = numpnts(unstable)
		printf "Stability over %d refits from other samples and seeds: adjusted Rand index with this result median %.4g, lowest %.4g\r", nStability, ariMedian, ariLowest
		printf "Class stability (mean best Jaccard; from 0.75 stable, below 0.5 dissolved): %s\r", Fractions(stabilityByClass, 1)
		if (nUnstable > 0)
			printf "WARNING: %d class(es) are not reproduced across refits (stability below 0.75); treat their membership as uncertain.\r", nUnstable
		endif
	endif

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

	// Spectra and loadings get an energy axis only when the energies are evenly spaced.
	variable even = EvenlySpaced(energies)
	if (even)
		SetScale/P x, energies[0], (energies[nE - 1] - energies[0]) / max(1, nE - 1), units, spectraNorm, spectraRaw, vectors
	else
		SetScale/P x, 0, 1, "", spectraNorm, spectraRaw, vectors
		printf "Energies are not evenly spaced: spectra and loadings are indexed by layer; plot them against %senergies\r", GetDataFolder(1, outDFR)
	endif

	Redimension/E=1/N=(nx,ny) clusterFlat, rowW, denominator, residual, residualRatio, outliers, pixelStability
	CopyScales/P w3d, clusterFlat, rowW, denominator, residual, residualRatio, outliers, pixelStability, scoreImages
	SetScale/P z, 0, 1, "", scoreImages
	Duplicate/O scoreImages, outDFR:scores
	Duplicate/O clusterFlat, outDFR:clusters
	Duplicate/O spectraNorm, outDFR:clusterSpectraNorm
	Duplicate/O spectraRaw, outDFR:clusterSpectraRaw
	Duplicate/O denominator, outDFR:denominator
	Duplicate/O vectors, outDFR:loadings
	Duplicate/O values, outDFR:eigenvalues
	Duplicate/O splitValues, outDFR:splitHalf
	Duplicate/O residual, outDFR:residual
	Duplicate/O residualRatio, outDFR:residualRatio
	Duplicate/O outliers, outDFR:outliers
	Duplicate/O energies, outDFR:energies
	Duplicate/O stabilityByClass, outDFR:classJaccard
	Duplicate/O stabilityARI, outDFR:stabilityARI
	Duplicate/O pixelStability, outDFR:pixelStability
	WAVE/SDFR=outDFR clustersOut = clusters
	string info
	sprintf info, "source=%s;noNorm=%d;preFirst=%g;preLast=%g;preFromE=%.10g;preToE=%.10g;energyUnits=%s;evenEnergies=%d;minSignal=%g;valid=%d;lowSignal=%d;dimPixels=%d;elbow=%d;nKeep=%d;K=%d;whiten=%d;outlierZ=%g;outliers=%d;clustered=%d;seed=0.2468;sample=%d;", GetWavesDataFolder(w3d, 2), noNorm, preFirst, preLast, preE0, preE1, units, even, minSignalGiven, nValid, nLow, nDim, kElbow, nKeep, nFinal, whiten, outlierZ, nValid - nClustered, nClustered, nSample
	info += "kmeansIterations=" + num2str(finalIterations) + ";kmeansConverged=" + num2str(fitIterations[0] > 0) + ";"
	info += "refits=" + num2str(nStability) + ";ariMedian=" + num2str(ariMedian, "%.6g") + ";ariLowest=" + num2str(ariLowest, "%.6g") + ";unstableClasses=" + num2str(nUnstable) + ";"
	Note/K clustersOut, info
	printf "Class fractions: %s\rResults: %s\r", Fractions(sizes, nClustered), GetDataFolder(1, outDFR)

	SetDataFolder savedDFR
	return outDFR
End

static Function ShowResults(DFREF outDFR)
	WAVE/SDFR=outDFR scoresOut = scores, clustersOut = clusters, spectraOut = clusterSpectraNorm, eigenOut = eigenvalues, energiesOut = energies
	variable i, nFinal = DimSize(spectraOut, 1), even = EvenlySpaced(energiesOut)
	string win = ATH_Display#NewImg(scoresOut)
	win = ATH_Display#NewImg(clustersOut)
	ModifyImage/W=$win $NameOfWave(clustersOut), ctab={-0.5, nFinal - 0.5, Rainbow, 0}
	WAVE/SDFR=outDFR stabilityOut = pixelStability
	if (WaveMax(stabilityOut) >= 0)
		win = ATH_Display#NewImg(stabilityOut)
		ModifyImage/W=$win $NameOfWave(stabilityOut), ctab={0, 1, Grays, 0}
	endif
	Display eigenOut as "Scree"
	ModifyGraph log(left)=1, mode=4, marker=19
	if (even)
		Display spectraOut[][0] as "Cluster spectra"
	else
		Display spectraOut[][0] vs energiesOut as "Cluster spectra"
	endif
	for (i = 1; i < nFinal; i += 1)
		if (even)
			AppendToGraph spectraOut[][i]
		else
			AppendToGraph spectraOut[][i] vs energiesOut
		endif
	endfor
End

static Function Report(string checkName, variable passed, string detail, variable &failed)
	printf "%s  %s: %s\r", SelectString(passed, "FAIL", "PASS"), checkName, detail
	failed += !passed
End

// ------------------------------------------------------- //
// Known-answer tests
// ------------------------------------------------------- //

/// @brief Run every synthetic check; their temporary folder is removed.
static Function KnownAnswerTest()
	DFREF savedDFR = GetDataFolderDFR()
	SetDataFolder root:
	string folder = "root:" + UniqueName("ATH_PCATest", 11, 0)
	variable failed = 0, group
	NewDataFolder/S $folder
	DFREF testDFR = GetDataFolderDFR()
	// Four phases, one covering about 1% of the pixels, under uneven brightness.
	Make/FREE/D/N=(60,4) known = 1 + 0.5 * exp(-((p - 20 - 10 * q) / 4)^2)
	Make/FREE/D/N=(128,97) truth = p < 40 ? (q < 30 ? 0 : 1) : 2
	truth[100,110][20,30] = 3
	SetRandomSeed 0.7531
	WAVE phantom = MakePhantom("phantom", truth, known, 0, 0.01)
	phantom[5][7][33] = NaN
	phantom[6][8][3] = NaN
	// A single-layer spike, which the residual test must flag; the 1% phase must not be flagged.
	phantom[60][50][45] *= 1.5
	for (group = 0; group < 11; group += 1)
		SetDataFolder testDFR
		try
			switch (group)
				case 0:
					KnownAnswerRun(phantom, truth, known, 0, 10, failed)
					break
				case 1:
					KnownAnswerRun(phantom, truth, known, 1, inf, failed)
					break
				case 2:
					SlabInvarianceCheck(phantom, failed)
					break
				case 3:
					NoNormCheck(phantom, failed)
					break
				case 4:
					PoissonCheck(failed)
					break
				case 5:
					FewEnergiesCheck(failed)
					break
				case 6:
					EnergyCheck(failed)
					break
				case 7:
					ValidationCheck(phantom, failed)
					break
				case 8:
					DimPixelCheck(failed)
					break
				case 9:
					StabilityCheck(failed)
					break
				case 10:
					ConvergenceCheck(failed)
					break
			endswitch
			AbortOnRTE
		catch
			string message = GetRTErrMessage()
			variable clearError = GetRTError(1)
			printf "FAIL  check group %d stopped%s\r", group, SelectString(strlen(message) > 0, "", ": " + message)
			failed += 1
		endtry
	endfor
	SetDataFolder savedDFR
	KillDataFolder/Z $folder
	printf "\rKnownAnswerTest: %d failure(s)\r", failed
End

/// @brief A stack whose pixel (x, y) holds the spectrum of phase truth[x][y] under smooth uneven brightness.
///
/// noiseKind 0: multiplicative Gaussian noise of relative size level on a mean of 100.
/// noiseKind 1: Poisson counts with a mean of level at unit brightness.
static Function/WAVE MakePhantom(string name, WAVE truth, WAVE known, variable noiseKind, variable level)
	variable nx = DimSize(truth, 0), ny = DimSize(truth, 1), nE = DimSize(known, 0)
	Make/FREE/D/N=(nx,ny) bright = 1 + 0.3 * sin(2 * Pi * p / nx) * cos(2 * Pi * q / ny)
	Make/O/S/N=(nx,ny,nE) $name/WAVE=stack
	if (noiseKind == 0)
		stack = 100 * bright[p][q] * known[r][truth[p][q]] * (1 + gnoise(level))
	else
		stack = poissonNoise(level * bright[p][q] * known[r][truth[p][q]])
	endif
	return stack
End

/// @brief Normalised reference matrix built pixel by pixel: rows are pixels, zero rows where a layer is bad.
static Function/WAVE ReferenceMatrix(WAVE stack, variable preFirst, variable preLast, variable noNorm)
	variable nx = DimSize(stack, 0), nPixels = nx * DimSize(stack, 1), nE = DimSize(stack, 2), i
	Make/FREE/D/N=(nPixels,nE) rawFlat = stack[mod(p, nx)][floor(p / nx)][q]
	Make/FREE/D/N=(nPixels) pre = 0, usable = 1
	for (i = 0; i < nE; i += 1)
		usable = usable[p] && numtype(rawFlat[p][i]) == 0 && rawFlat[p][i] != 0
	endfor
	if (!noNorm)
		for (i = preFirst; i <= preLast; i += 1)
			pre += rawFlat[p][i] / (preLast - preFirst + 1)
		endfor
	endif
	Make/FREE/D/N=(nPixels,nE) reference = (usable[p] && (noNorm || pre[p] > 0)) ? rawFlat[p][q] / (noNorm ? 1 : pre[p]) : 0
	return reference
End

/// @brief Eigenvalues and eigenvectors of the first nCheck components against MatrixSVD of the reference.
static Function EigenCheck(WAVE reference, WAVE eigenOut, WAVE loadingsOut, variable nCheck, variable &failed)
	MatrixSVD/DACA/U=1/V=1 reference
	WAVE M_VT, W_W
	Make/FREE/D/N=(nCheck) valueErr = abs(eigenOut[p] / W_W[p]^2 - 1)
	Report("Eigenvalues match MatrixSVD", WaveMax(valueErr) < 1e-8, "largest relative error " + num2str(WaveMax(valueErr)), failed)
	MatrixOP/FREE overlap = abs(M_VT x loadingsOut)
	Make/FREE/D/N=(nCheck) cosines = overlap[p][p]
	Report("Eigenvectors match MatrixSVD", WaveMin(cosines) > 0.999999, "lowest |cos| " + num2str(WaveMin(cosines)), failed)
End

/// @brief Counts of each phase (rows) in each class (columns) over the clustered pixels.
static Function/WAVE Confusion(WAVE clustersOut, WAVE truth, variable nPhases)
	variable nOut = WaveMax(clustersOut) + 1, i
	Make/FREE/D/N=(nPhases, nOut) counts = 0
	for (i = 0; i < numpnts(truth); i += 1)
		if (numtype(clustersOut[i]) == 0)
			counts[truth[i]][clustersOut[i]] += 1
		endif
	endfor
	return counts
End

/// @brief Fraction of clustered pixels in the class holding most of their phase; classOf maps phase to class.
static Function PhaseRecovery(WAVE clustersOut, WAVE truth, variable nPhases, WAVE classOf, variable &nExcluded)
	WAVE counts = Confusion(clustersOut, truth, nPhases)
	variable i, j, best, correct = 0
	Redimension/N=(nPhases) classOf
	for (i = 0; i < nPhases; i += 1)
		best = -1
		for (j = 0; j < DimSize(counts, 1); j += 1)
			if (counts[i][j] > best)
				best = counts[i][j]
				classOf[i] = j
			endif
		endfor
		correct += best
	endfor
	nExcluded = numpnts(truth) - sum(counts)
	return correct / sum(counts)
End

/// @brief The main phantom: PCA against MatrixSVD, scores, residuals, split-half, exclusions, classes and spectra.
static Function KnownAnswerRun(WAVE phantom, WAVE truth, WAVE known, variable whiten, variable outlierZ, variable &failed)
	variable nx = DimSize(phantom, 0), ny = DimSize(phantom, 1), nE = DimSize(phantom, 2), nPixels = nx * ny, i, layerIndex
	variable flagged = numtype(outlierZ) == 0
	WAVE layerE = LayerEnergies(phantom, $"")
	// The slab size of 7 rows leaves a shorter last slab, so slab joins are tested too.
	DFREF outDFR = TestCore(phantom, layerE, 0, 9, 0, 4, 4, 0, whiten, outlierZ, 8 * nx * nE * 7)
	WAVE/SDFR=outDFR clustersOut = clusters, spectraNorm = clusterSpectraNorm, spectraRaw = clusterSpectraRaw
	WAVE/SDFR=outDFR residualOut = residual, outliersOut = outliers
	WAVE/SDFR=outDFR eigenOut = eigenvalues, loadingsOut = loadings, scoresOut = scores, splitOut = splitHalf
	printf "---- Known answers, whiten=%d, outlierZ=%g ----\r", whiten, outlierZ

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

	EigenCheck(normFlat, eigenOut, loadingsOut, 4, failed)
	variable kElbow = ScreeElbow(eigenOut)
	Report("Scree elbow finds the four phases", kElbow == 4, num2str(kElbow) + " component(s) of 4 expected", failed)

	MatrixOP/FREE directScores = normFlat x loadingsOut
	Make/FREE/D/N=(nPixels,DimSize(scoresOut, 2)) scoreErr = valid[p] ? abs(scoresOut[mod(p, nx)][floor(p / nx)][q] - directScores[p][q]) : 0
	Report("Score images match direct projection", WaveMax(scoreErr) < 1e-4, "largest error " + num2str(WaveMax(scoreErr)), failed)

	MatrixOP/FREE normSq = sumRows(magSqr(normFlat))
	Make/FREE/D/N=(nPixels) keptSq = 0
	for (i = 0; i < 4; i += 1)
		keptSq += directScores[p][i]^2
	endfor
	Make/FREE/D/N=(nPixels) residualErr = valid[p] ? abs(residualOut[mod(p, nx)][floor(p / nx)] - (normSq[p][0] - keptSq[p])) : 0
	Report("Residuals match direct projection", WaveMax(residualErr) < 1e-9, "largest error " + num2str(WaveMax(residualErr)), failed)
	MatrixOP/FREE rawMeans = sumRows(rawFlat) / numCols(rawFlat)
	WAVE/SDFR=outDFR ratioOut = residualRatio
	Make/FREE/D/N=(nPixels) ratioErr = valid[p] ? abs(ratioOut[mod(p, nx)][floor(p / nx)] * (10 / preAll[p])^2 * rawMeans[p][0] / (normSq[p][0] - keptSq[p]) - 1) : 0
	Report("Residual/noise matches direct computation", WaveMax(ratioErr) < 1e-9, "largest relative error " + num2str(WaveMax(ratioErr)), failed)
	if (flagged)
		Report("Outlier test flags only the spike", sum(outliersOut) == 1 && outliersOut[60][50] == 1, num2str(sum(outliersOut)) + " flagged, spike " + SelectString(outliersOut[60][50], "missed", "flagged"), failed)
	else
		Report("No outliers are left out with outlierZ=inf", sum(outliersOut) == 0, num2str(sum(outliersOut)) + " flagged", failed)
	endif

	// Component 1 is excluded: the phases barely differ along it, so each half's denominator noise lowers its r.
	Duplicate/FREE/R=[1,3] splitOut, splitSignal
	Duplicate/FREE/R=[4,9] splitOut, splitNoise
	Report("Split-half separates signal from noise", WaveMin(splitSignal) > 0.9 && WaveMax(splitNoise) < 0.5, "components 2-4 at least " + num2str(WaveMin(splitSignal)) + ", noise at most " + num2str(WaveMax(splitNoise)) + ", component 1 " + num2str(splitOut[0]), failed)

	Make/FREE/D/N=(nE) evenLayers = mod(p, 2) == 0
	WAVE evenW = HalfWeights(phantom, valid, evenLayers, 0, 9, 0, 7)
	Make/FREE/D/N=(nPixels) halfErr = valid[p] ? abs(evenW[p] * preEven[p] / 5 - 1) : 0
	Report("Split-half uses its own denominator", WaveMax(halfErr) < 1e-10, "largest relative error " + num2str(WaveMax(halfErr)), failed)

	// Match each known phase to the class holding most of its pixels.
	Make/FREE/D/N=4 classOf
	variable nExcluded
	variable recovered = PhaseRecovery(clustersOut, truth, 4, classOf, nExcluded)
	Duplicate/FREE classOf, sortedClasses
	Sort sortedClasses, sortedClasses
	Make/FREE/D/N=4 classMissing = sortedClasses[p] != p
	Report("Bad pixels" + SelectString(flagged, "", " and the outlier") + " are excluded", nExcluded == 2 + flagged, num2str(nExcluded) + " excluded of " + num2str(2 + flagged) + " expected", failed)
	Report("Classes recover the four phases", DimSize(spectraNorm, 1) == 4 && sum(classMissing) == 0 && recovered >= 0.999, num2str(DimSize(spectraNorm, 1)) + " classes, " + num2str(recovered) + " of pixels correct", failed)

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

/// @brief Splitting the stack into slabs must not change any result.
static Function SlabInvarianceCheck(WAVE phantom, variable &failed)
	variable nx = DimSize(phantom, 0), ny = DimSize(phantom, 1), nE = DimSize(phantom, 2)
	WAVE layerE = LayerEnergies(phantom, $"")
	DFREF slabbed = TestCore(phantom, layerE, 0, 9, 0, 4, 4, 0, 0, inf, 8 * nx * nE * 5)
	DFREF whole = TestCore(phantom, layerE, 0, 9, 0, 4, 4, 0, 0, inf, 1e15)
	print "---- Known answers, 5-row slabs against a single slab ----"
	WAVE/SDFR=slabbed valuesA = eigenvalues, scoresA = scores, clustersA = clusters
	WAVE/SDFR=whole valuesB = eigenvalues, scoresB = scores, clustersB = clusters
	Make/FREE/D/N=10 valueErr = abs(valuesA[p] / valuesB[p] - 1)
	MatrixOP/FREE scoreDiff = abs(replaceNaNs(scoresA, 0) - replaceNaNs(scoresB, 0))
	MatrixOP/FREE sameClass = sum(equal(replaceNaNs(clustersA, -1), replaceNaNs(clustersB, -1)))
	Report("Eigenvalues do not depend on the slab size", WaveMax(valueErr) < 1e-8, "largest relative difference " + num2str(WaveMax(valueErr)), failed)
	Report("Scores do not depend on the slab size", WaveMax(scoreDiff) < 1e-5, "largest difference " + num2str(WaveMax(scoreDiff)), failed)
	Report("Classes do not depend on the slab size", sameClass[0] == nx * ny, num2str(nx * ny - sameClass[0]) + " pixel(s) differ", failed)
End

/// @brief noNorm=1: the PCA of the raw data, with minSignal ignored.
static Function NoNormCheck(WAVE phantom, variable &failed)
	variable nx = DimSize(phantom, 0), ny = DimSize(phantom, 1), nE = DimSize(phantom, 2), nPixels = nx * ny
	WAVE layerE = LayerEnergies(phantom, $"")
	DFREF outDFR = TestCore(phantom, layerE, NaN, NaN, 1, 4, 4, 5, 0, inf, 8 * nx * nE * 7)
	print "---- Known answers, noNorm=1 with minSignal=5 ----"
	WAVE/SDFR=outDFR eigenOut = eigenvalues, loadingsOut = loadings, scoresOut = scores, spectraNorm = clusterSpectraNorm
	WAVE/SDFR=outDFR spectraRaw = clusterSpectraRaw, denomOut = denominator, splitOut = splitHalf, clustersOut = clusters
	string info = note(clustersOut)
	WAVE reference = ReferenceMatrix(phantom, NaN, NaN, 1)
	MatrixOP/FREE usableRows = sum(greater(sumRows(abs(reference)), 0))
	Report("minSignal is ignored and every pixel without a bad layer is used", NumberByKey("valid", info, "=", ";") == usableRows[0] && usableRows[0] == nPixels - 2, num2str(NumberByKey("valid", info, "=", ";")) + " valid of " + num2str(nPixels - 2) + " expected", failed)
	EigenCheck(reference, eigenOut, loadingsOut, 4, failed)
	MatrixOP/FREE directScores = reference x loadingsOut
	MatrixOP/FREE scoreScale = maxVal(abs(directScores))
	Make/FREE/D/N=(nPixels,DimSize(scoresOut, 2)) scoreErr = numtype(scoresOut[mod(p, nx)][floor(p / nx)][q]) == 0 ? abs(scoresOut[mod(p, nx)][floor(p / nx)][q] - directScores[p][q]) : 0
	Report("Score images match direct projection", WaveMax(scoreErr) < 1e-6 * scoreScale[0], "largest error " + num2str(WaveMax(scoreErr)) + " of scores up to " + num2str(scoreScale[0]), failed)
	MatrixOP/FREE specDiff = maxVal(abs(spectraNorm - spectraRaw))
	MatrixOP/FREE specScale = maxVal(abs(spectraRaw))
	Report("Normalised and raw spectra are the same", specDiff[0] <= 1e-12 * specScale[0], "largest difference " + num2str(specDiff[0]), failed)
	Report("The denominator is 1 everywhere", WaveMin(denomOut) == 1 && WaveMax(denomOut) == 1, "", failed)
	Duplicate/FREE/R=[0,3] splitOut, splitSignal
	Report("Split-half values are computed", numtype(sum(splitSignal)) == 0, "components 1-4: " + num2str(WaveMin(splitSignal)) + " to " + num2str(WaveMax(splitSignal)), failed)
End

/// @brief Poisson counts: elbow, PCA, false outlier flags, phases and spectra, and more classes than phases.
static Function PoissonCheck(variable &failed)
	variable nx = 90, ny = 70, nE = 40, nPixels = nx * ny, i, nExcluded
	Make/FREE/D/N=(nE,3) known = 1 + 0.6 * exp(-((p - 14 - 8 * q) / 3)^2)
	Make/FREE/D/N=(nx,ny) truth = p < 30 ? 0 : (q < 35 ? 1 : 2)
	SetRandomSeed 0.1357
	WAVE stack = MakePhantom("poissonStack", truth, known, 1, 400)
	WAVE layerE = LayerEnergies(stack, $"")
	DFREF outDFR = TestCore(stack, layerE, 0, 5, 0, 0, 3, 0, 0, 10, 8 * nx * nE * 16)
	print "---- Known answers, Poisson counts with a mean of 400 ----"
	WAVE/SDFR=outDFR eigenOut = eigenvalues, loadingsOut = loadings, clustersOut = clusters, spectraNorm = clusterSpectraNorm, outliersOut = outliers
	string info = note(clustersOut)
	Report("Scree elbow finds the three phases", NumberByKey("elbow", info, "=", ";") == 3, num2str(NumberByKey("elbow", info, "=", ";")) + " component(s) of 3 expected", failed)
	EigenCheck(ReferenceMatrix(stack, 0, 5, 0), eigenOut, loadingsOut, 3, failed)
	Report("Outlier test flags at most 0.1% of pixels under its own noise model", sum(outliersOut) <= 0.001 * nPixels, num2str(sum(outliersOut)) + " flagged of " + num2str(nPixels), failed)
	Make/FREE/D/N=3 classOf
	variable recovered = PhaseRecovery(clustersOut, truth, 3, classOf, nExcluded)
	Report("Classes recover the three phases", recovered >= 0.999, num2str(recovered) + " of pixels correct", failed)
	Make/FREE/D/N=3 preKnown = 0
	for (i = 0; i <= 5; i += 1)
		preKnown += known[i][p] / 6
	endfor
	Make/FREE/D/N=(nE,3) normErr = abs(spectraNorm[p][classOf[q]] - known[p][q] / preKnown[q])
	Report("Normalised spectra match the known spectra", WaveMax(normErr) < 0.01, "largest error " + num2str(WaveMax(normErr)), failed)

	DFREF moreDFR = TestCore(stack, layerE, 0, 5, 0, 3, 6, 0, 0, inf, 8 * nx * nE * 16)
	print "---- Known answers, K=6 for three phases ----"
	WAVE/SDFR=moreDFR moreClusters = clusters
	WAVE counts = Confusion(moreClusters, truth, 3)
	variable j, lowestPurity = 1
	Make/FREE/D/N=3 covered = 0
	for (j = 0; j < DimSize(counts, 1); j += 1)
		MatrixOP/FREE column = col(counts, j)
		if (sum(column) > 0)
			lowestPurity = min(lowestPurity, WaveMax(column) / sum(column))
			WaveStats/Q/M=1 column
			covered[V_maxRowLoc] = 1
		endif
	endfor
	Report("With K=6 every class lies within one phase", lowestPurity >= 0.99, "lowest purity " + num2str(lowestPurity) + " over " + num2str(DimSize(counts, 1)) + " classes", failed)
	Report("With K=6 every phase keeps a class of its own", sum(covered) == 3, num2str(sum(covered)) + " of 3 phases", failed)
End

/// @brief Few energies on a non-square image: eight layers, so fewer than 20 components and 4 split-half values.
static Function FewEnergiesCheck(variable &failed)
	variable nx = 50, ny = 33, nE = 8, nExcluded
	Make/FREE/D/N=(nE,2) known = 1 + 0.5 * exp(-((p - 4 - 2 * q) / 1)^2)
	Make/FREE/D/N=(nx,ny) truth = p < 20 ? 0 : 1
	SetRandomSeed 0.2222
	WAVE stack = MakePhantom("fewStack", truth, known, 0, 0.005)
	WAVE layerE = LayerEnergies(stack, $"")
	DFREF outDFR = TestCore(stack, layerE, 0, 1, 0, 0, 2, 0, 0, inf, 8 * nx * nE * 4)
	print "---- Known answers, 8 energies on a 50 x 33 image ----"
	WAVE/SDFR=outDFR eigenOut = eigenvalues, loadingsOut = loadings, scoresOut = scores, splitOut = splitHalf, clustersOut = clusters
	Report("One score image per component", DimSize(scoresOut, 2) == nE && DimSize(splitOut, 0) == nE, num2str(DimSize(scoresOut, 2)) + " score images, " + num2str(DimSize(splitOut, 0)) + " split-half entries", failed)
	EigenCheck(ReferenceMatrix(stack, 0, 1, 0), eigenOut, loadingsOut, 2, failed)
	Make/FREE/D/N=2 classOf
	variable recovered = PhaseRecovery(clustersOut, truth, 2, classOf, nExcluded)
	Report("Classes recover the two phases", recovered >= 0.999, num2str(recovered) + " of pixels correct", failed)
End

/// @brief Energy axis, pre-edge selection by energy, and refusal of bad energies or pre-edges.
static Function EnergyCheck(variable &failed)
	variable nE = 30, firstLayer, lastLayer, refused, cleared
	print "---- Energy axis and pre-edge selection (the errors printed below are expected) ----"
	Make/FREE/D/N=(nE) uneven = p < 10 ? 840 + 0.5 * p : 845 + 0.2 * (p - 10)
	[firstLayer, lastLayer] = LayersInEnergyRange(uneven, 840, 844.6)
	Report("An energy range selects its layers", firstLayer == 0 && lastLayer == 9, num2str(firstLayer) + " to " + num2str(lastLayer), failed)
	[firstLayer, lastLayer] = LayersInEnergyRange(uneven, 844.6, 840)
	Report("An energy range works in either order", firstLayer == 0 && lastLayer == 9, num2str(firstLayer) + " to " + num2str(lastLayer), failed)
	[firstLayer, lastLayer] = ResolvePreEdge(uneven, 0, NaN, NaN, 845.1, 845.5)
	Report("A pre-edge given in energy resolves to layers", firstLayer == 11 && lastLayer == 12, num2str(firstLayer) + " to " + num2str(lastLayer), failed)

	refused = 0
	try
		[firstLayer, lastLayer] = ResolvePreEdge(uneven, 0, NaN, NaN, NaN, NaN); AbortOnRTE
	catch
		refused = 1
		cleared = GetRTError(1)
	endtry
	Report("A missing pre-edge is refused", refused, "", failed)
	refused = 0
	try
		[firstLayer, lastLayer] = ResolvePreEdge(uneven, 0, 0, 9, 840, 844); AbortOnRTE
	catch
		refused = 1
		cleared = GetRTError(1)
	endtry
	Report("A pre-edge given both ways is refused", refused, "", failed)
	refused = 0
	try
		[firstLayer, lastLayer] = ResolvePreEdge(uneven, 0, NaN, NaN, 900, 910); AbortOnRTE
	catch
		refused = 1
		cleared = GetRTError(1)
	endtry
	Report("An energy range with no layers is refused", refused, "", failed)

	Make/FREE/D/N=(nE,2) known = 1 + 0.5 * exp(-((p - 18 - 4 * q) / 2)^2)
	Make/FREE/D/N=(24,16) truth = p < 12 ? 0 : 1
	SetRandomSeed 0.3333
	WAVE stack = MakePhantom("energyStack", truth, known, 0, 0.005)
	Make/FREE/D/N=(nE - 1) shortE = p
	Make/FREE/D/N=(nE) zigzag = mod(p, 2)
	refused = 0
	try
		WAVE refusedShort = LayerEnergies(stack, shortE); AbortOnRTE
	catch
		refused = 1
		cleared = GetRTError(1)
	endtry
	Report("Energies of the wrong length are refused", refused, "", failed)
	refused = 0
	try
		WAVE refusedZigzag = LayerEnergies(stack, zigzag); AbortOnRTE
	catch
		refused = 1
		cleared = GetRTError(1)
	endtry
	Report("Energies that are not monotonic are refused", refused, "", failed)

	WAVE unevenE = LayerEnergies(stack, uneven)
	DFREF unevenDFR = TestCore(stack, unevenE, 0, 9, 0, 2, 2, 0, 0, inf, 1e15)
	WAVE/SDFR=unevenDFR energiesOut = energies, spectraOut = clusterSpectraNorm, loadingsOut = loadings, clustersOut = clusters, valuesUneven = eigenvalues
	MatrixOP/FREE energyDiff = maxVal(abs(energiesOut - uneven))
	Report("Uneven energies are saved with the results", energyDiff[0] == 0, "largest difference " + num2str(energyDiff[0]), failed)
	Report("Spectra and loadings of uneven energies are indexed by layer", DimOffset(spectraOut, 0) == 0 && DimDelta(spectraOut, 0) == 1 && DimOffset(loadingsOut, 0) == 0 && DimDelta(loadingsOut, 0) == 1, "", failed)
	Report("The note records uneven energies", NumberByKey("evenEnergies", note(clustersOut), "=", ";") == 0, "", failed)

	SetScale/P z, 840, 0.5, "eV", stack
	WAVE evenE = LayerEnergies(stack, $"")
	DFREF evenDFR = TestCore(stack, evenE, 0, 9, 0, 2, 2, 0, 0, inf, 1e15)
	WAVE/SDFR=evenDFR spectraEven = clusterSpectraNorm, energiesEven = energies, valuesEven = eigenvalues
	Report("Even z-scaling gives spectra an energy axis", abs(DimOffset(spectraEven, 0) - 840) < 1e-12 && abs(DimDelta(spectraEven, 0) - 0.5) < 1e-12 && cmpstr(WaveUnits(spectraEven, 0), "eV") == 0, num2str(DimOffset(spectraEven, 0)) + " + " + num2str(DimDelta(spectraEven, 0)) + " " + WaveUnits(spectraEven, 0), failed)
	Report("Even z-scaling energies are saved with the results", abs(energiesEven[nE - 1] - 854.5) < 1e-9, num2str(energiesEven[nE - 1]), failed)
	Make/FREE/D/N=5 valueDiff = abs(valuesEven[p] / valuesUneven[p] - 1)
	Report("The energy axis does not change the PCA", WaveMax(valueDiff) == 0, "largest relative difference " + num2str(WaveMax(valueDiff)), failed)
End

/// @brief TestCore refuses pre-edge layers outside the stack and energies of the wrong length.
static Function ValidationCheck(WAVE phantom, variable &failed)
	variable nE = DimSize(phantom, 2), refused, cleared, i
	print "---- Input validation (the errors printed below are expected) ----"
	WAVE layerE = LayerEnergies(phantom, $"")
	Make/FREE/D badFirst = {0, 5, NaN, 2.5}
	Make/FREE/D badLast = {0, 2, 9, 9}
	badLast[0] = nE
	for (i = 0; i < 4; i += 1)
		refused = 0
		try
			DFREF outDFR = TestCore(phantom, layerE, badFirst[i], badLast[i], 0, 4, 4, 0, 0, inf, 1e15); AbortOnRTE
		catch
			refused = 1
			cleared = GetRTError(1)
		endtry
		Report("Pre-edge layers " + num2str(badFirst[i]) + " to " + num2str(badLast[i]) + " are refused", refused, "", failed)
	endfor
	Make/FREE/D/N=(nE - 1) shortE = p
	refused = 0
	try
		DFREF shortDFR = TestCore(phantom, shortE, 0, 9, 0, 4, 4, 0, 0, inf, 1e15); AbortOnRTE
	catch
		refused = 1
		cleared = GetRTError(1)
	endtry
	Report("TestCore refuses energies of the wrong length", refused, "", failed)
End

/// @brief Dim pixels are counted, and minSignal leaves out exactly those pixels.
static Function DimPixelCheck(variable &failed)
	variable nx = 30, ny = 20, nE = 20
	Make/FREE/D/N=(nE,2) known = 1 + 0.5 * exp(-((p - 10 - 4 * q) / 2)^2)
	Make/FREE/D/N=(nx,ny) truth = p < 15 ? 0 : 1
	SetRandomSeed 0.4444
	WAVE stack = MakePhantom("dimStack", truth, known, 0, 0.005)
	stack[3,7][4,8][] *= 0.05
	WAVE layerE = LayerEnergies(stack, $"")
	DFREF allDFR = TestCore(stack, layerE, 0, 4, 0, 2, 2, 0, 0, inf, 1e15)
	DFREF cutDFR = TestCore(stack, layerE, 0, 4, 0, 2, 2, 20, 0, inf, 1e15)
	print "---- Known answers, 25 pixels at 5% brightness ----"
	WAVE/SDFR=allDFR clustersAll = clusters
	WAVE/SDFR=cutDFR clustersCut = clusters
	string infoAll = note(clustersAll), infoCut = note(clustersCut)
	Report("Pixels below 10% of the median pre-edge are counted", NumberByKey("dimPixels", infoAll, "=", ";") == 25, num2str(NumberByKey("dimPixels", infoAll, "=", ";")) + " of 25", failed)
	Report("minSignal leaves out exactly the dim pixels", NumberByKey("lowSignal", infoCut, "=", ";") == 25 && NumberByKey("valid", infoCut, "=", ";") == nx * ny - 25 && NumberByKey("dimPixels", infoCut, "=", ";") == 0, "lowSignal " + num2str(NumberByKey("lowSignal", infoCut, "=", ";")) + ", valid " + num2str(NumberByKey("valid", infoCut, "=", ";")) + " of " + num2str(nx * ny - 25), failed)
End

/// @brief Stability measures on labellings and point sets with known answers, and their use in TestCore.
static Function StabilityCheck(variable &failed)
	variable nSample, wcssMin, wcssMax, i, nx = 60, ny = 40, nE = 30
	print "---- Known answers, stability measures ----"
	// Hand-computed example: ARI = (4 - 2.8) / (6.5 - 2.8) = 12/37; best Jaccard 2/3 and 3/4.
	Make/FREE/D labelsA = {0, 0, 0, 1, 1, 1}
	Make/FREE/D labelsB = {0, 0, 1, 1, 1, 1}
	WAVE pairCounts = Contingency(labelsA, 2, labelsB, 2)
	Report("Contingency table of a hand-counted example", pairCounts[0][0] == 2 && pairCounts[0][1] == 1 && pairCounts[1][0] == 0 && pairCounts[1][1] == 3, "", failed)
	Report("Adjusted Rand index of a hand-computed example", abs(AdjustedRandIndex(pairCounts) - 12 / 37) < 1e-12, num2str(AdjustedRandIndex(pairCounts)) + " of " + num2str(12 / 37), failed)
	WAVE bestMatch = BestJaccard(pairCounts)
	Report("Best Jaccard of a hand-computed example", abs(bestMatch[0] - 2 / 3) < 1e-12 && abs(bestMatch[1] - 0.75) < 1e-12, num2str(bestMatch[0]) + ", " + num2str(bestMatch[1]), failed)
	Make/FREE/D/N=6 swapped = 1 - labelsA[p]
	WAVE swappedCounts = Contingency(labelsA, 2, swapped, 2)
	WAVE swappedMatch = BestJaccard(swappedCounts)
	Report("Relabelled classes agree completely", AdjustedRandIndex(swappedCounts) == 1 && WaveMin(swappedMatch) == 1, "", failed)

	SetRandomSeed 0.6666
	Make/FREE/D/N=1000 randomA = min(floor(abs(enoise(4))), 3), randomB = min(floor(abs(enoise(5))), 4)
	WAVE randomCounts = Contingency(randomA, 4, randomB, 5)
	Make/FREE/D/N=(4,5) loopCounts = 0
	for (i = 0; i < 1000; i += 1)
		loopCounts[randomA[i]][randomB[i]] += 1
	endfor
	MatrixOP/FREE countDiff = maxVal(abs(randomCounts - loopCounts))
	Report("Contingency table matches a direct count", countDiff[0] == 0 && sum(randomCounts) == 1000, "", failed)

	// Three blobs 10 standard deviations apart: every refit must find the same classes.
	SetRandomSeed 0.7777
	Make/FREE/D/N=(2,3000) blobs = gnoise(1) + (p == 0 ? 10 * (mod(q, 3) == 1) : 10 * (mod(q, 3) == 2))
	WAVE blobLabels = FitClasses(blobs, 3, 0, nSample, wcssMin, wcssMax)
	Make/FREE/D/N=0 blobARI, blobAgreement
	WAVE blobStability = ClassStability(blobs, blobLabels, WaveMax(blobLabels) + 1, 3, 5, blobARI, blobAgreement)
	Report("Well-separated blobs are stable", WaveMin(blobStability) >= 0.99 && WaveMin(blobARI) >= 0.99 && mean(blobAgreement) >= 0.99, "lowest class stability " + num2str(WaveMin(blobStability)) + ", lowest ARI " + num2str(WaveMin(blobARI)) + ", mean pixel agreement " + num2str(mean(blobAgreement)), failed)

	// Points evenly spaced on a ring have no preferred split, so halves found from other samples and seeds
	// must disagree.
	SetRandomSeed 0.8888
	Make/FREE/D/N=1000 angle = 2 * Pi * p / 1000, radius = 1 + gnoise(0.001)
	Make/FREE/D/N=(2,1000) ring = p == 0 ? radius[q] * cos(angle[q]) : radius[q] * sin(angle[q])
	WAVE ringLabels = FitClasses(ring, 2, 0, nSample, wcssMin, wcssMax)
	Make/FREE/D/N=0 ringARI, ringAgreement
	WAVE ringStability = ClassStability(ring, ringLabels, WaveMax(ringLabels) + 1, 2, 10, ringARI, ringAgreement)
	Report("A ring split in two is reported unstable", WaveMin(ringStability) < 0.75 && StatsMedian(ringARI) < 0.6, "lowest class stability " + num2str(WaveMin(ringStability)) + ", median ARI " + num2str(StatsMedian(ringARI)), failed)

	// Parallel restarts must give exactly the serial result. On a ring split into 4 the restarts disagree,
	// so a shared random number generator or a job writing another job's entries would show.
	variable replicate, serialMin, serialMax, nMismatch = 0, largestDiff = 0
	Make/FREE/WAVE/N=8 ringSamples
	Make/FREE/D/N=8 ringReplicates = p + 1, parallelMin, parallelMax
	for (replicate = 1; replicate <= 8; replicate += 1)
		ringSamples[replicate - 1] = ReplicateSample(ring, replicate)
	endfor
	WAVE/WAVE parallelBest = BestRestarts(ringSamples, ringReplicates, 4, parallelMin, parallelMax)
	for (replicate = 1; replicate <= 8; replicate += 1)
		WAVE serialCentres = BestSampleFit(ringSamples[replicate - 1], 4, 5 * replicate, serialMin, serialMax)
		WAVE parallelCentres = parallelBest[replicate - 1]
		if (DimSize(serialCentres, 0) != DimSize(parallelCentres, 0) || DimSize(serialCentres, 1) != DimSize(parallelCentres, 1))
			nMismatch += 1
		else
			MatrixOP/FREE centreDiff = maxVal(abs(serialCentres - parallelCentres))
			largestDiff = max(largestDiff, centreDiff[0])
			nMismatch += centreDiff[0] != 0 || serialMin != parallelMin[replicate - 1] || serialMax != parallelMax[replicate - 1]
		endif
	endfor
	Report("Parallel k-means restarts equal the serial loop exactly", nMismatch == 0, num2str(nMismatch) + " of 8 replicates differ, largest centre difference " + num2str(largestDiff) + ", " + num2str(ThreadProcessorCount) + " threads", failed)

	// In TestCore: separated phases are stable, and the check leaves the reported classes unchanged.
	Make/FREE/D/N=(nE,3) known = 1 + 0.6 * exp(-((p - 12 - 6 * q) / 2.5)^2)
	Make/FREE/D/N=(nx,ny) truth = p < 20 ? 0 : (p < 40 ? 1 : 2)
	SetRandomSeed 0.9999
	WAVE stack = MakePhantom("stabilityStack", truth, known, 1, 400)
	WAVE layerE = LayerEnergies(stack, $"")
	DFREF plainDFR = TestCore(stack, layerE, 0, 4, 0, 3, 3, 0, 0, inf, 1e15)
	DFREF checkedDFR = TestCore(stack, layerE, 0, 4, 0, 3, 3, 0, 0, inf, 1e15, nStability=4)
	WAVE/SDFR=plainDFR clustersPlain = clusters
	WAVE/SDFR=checkedDFR clustersChecked = clusters, classOut = classJaccard, ariOut = stabilityARI, pixelOut = pixelStability
	string info = note(clustersChecked)
	MatrixOP/FREE sameClass = sum(equal(replaceNaNs(clustersPlain, -1), replaceNaNs(clustersChecked, -1)))
	Report("The stability check leaves the reported classes unchanged", sameClass[0] == nx * ny, num2str(nx * ny - sameClass[0]) + " pixel(s) differ", failed)
	Report("Separated phases are stable in TestCore", numpnts(ariOut) == 4 && WaveMin(ariOut) >= 0.99 && WaveMin(classOut) >= 0.99, "lowest ARI " + num2str(WaveMin(ariOut)) + ", lowest class stability " + num2str(WaveMin(classOut)), failed)
	Extract/FREE pixelOut, pixelValues, numtype(pixelOut) == 0
	Report("Pixel stability covers every clustered pixel", numpnts(pixelValues) == NumberByKey("clustered", info, "=", ";") && WaveMin(pixelValues) >= 0.75, num2str(numpnts(pixelValues)) + " pixels, lowest " + num2str(WaveMin(pixelValues)), failed)
	Report("The note records the refits", NumberByKey("refits", info, "=", ";") == 4 && NumberByKey("unstableClasses", info, "=", ";") == 0, "", failed)
End

/// @brief Number of members of pop (columns) whose nearest class mean is not their own class's, computed
/// member by member with plain loops, independently of LloydFit's matrix code. 0 means the labels are a
/// k-means fixed point.
static Function NotAtNearestMean(WAVE pop, WAVE labels, variable nClasses)
	variable nDims = DimSize(pop, 0), nMembers = DimSize(pop, 1), i, k, d, dist, best, bestClass, wrong = 0
	Make/FREE/D/N=(nDims, nClasses) sums = 0
	Make/FREE/D/N=(nClasses) counts = 0
	for (i = 0; i < nMembers; i += 1)
		counts[labels[i]] += 1
		for (d = 0; d < nDims; d += 1)
			sums[d][labels[i]] += pop[d][i]
		endfor
	endfor
	for (i = 0; i < nMembers; i += 1)
		best = inf
		bestClass = -1
		for (k = 0; k < nClasses; k += 1)
			if (counts[k] > 0)
				dist = 0
				for (d = 0; d < nDims; d += 1)
					dist += (pop[d][i] - sums[d][k] / counts[k])^2
				endfor
				if (dist < best)
					best = dist
					bestClass = k
				endif
			endif
		endfor
		wrong += bestClass != labels[i]
	endfor
	return wrong
End

/// @brief Within-class sum of squares of pop (members in columns) for the given labels.
static Function ClassWcss(WAVE pop, WAVE labels, variable nClasses)
	Make/FREE/D/N=(DimSize(pop, 1), nClasses) oneHot = labels[p] == q
	MatrixOP/FREE sums = pop x oneHot
	MatrixOP/FREE counts = sumCols(oneHot)
	Make/FREE/D/N=(DimSize(pop, 0), nClasses) means = counts[0][q] > 0 ? sums[p][q] / counts[0][q] : 0
	Make/FREE/D/N=(DimSize(pop, 0), DimSize(pop, 1)) resid = (pop[p][q] - means[p][labels[q]])^2
	return sum(resid)
End

/// @brief The final k-means fit converges to a k-means fixed point, in parallel exactly as one at a time.
static Function ConvergenceCheck(variable &failed)
	variable nMembers = 4000, nClasses = 5, fit, serialIterations, serialConverged, nDiffer = 0, iterationGap = 0
	variable fewestIterations = inf, notFixed = 0, nConverged = 0
	print "---- Known answers, k-means convergence ----"
	// Five overlapping blobs, started from k-means++ centres: the classes settle only after many iterations.
	SetRandomSeed 0.1212
	Make/FREE/D/N=(2, nMembers) blobs = gnoise(1.2) + (p == 0 ? 2 * mod(q, 5) : 1.5 * mod(7 * q, 5))
	Make/FREE/WAVE/N=4 startList
	for (fit = 0; fit < 4; fit += 1)
		startList[fit] = KMeansPlusPlus(blobs, nClasses, 3 + fit)
	endfor
	Make/FREE/D/N=4 iterations
	WAVE convergedLabels = ConvergeAll(blobs, startList, iterations)
	for (fit = 0; fit < 4; fit += 1)
		WAVE serialLabels = LloydFit(blobs, startList[fit], 1000, serialIterations, serialConverged)
		Make/FREE/D/N=(nMembers) differs = convergedLabels[p][fit] != serialLabels[p], fitLabels = convergedLabels[p][fit]
		nDiffer += sum(differs)
		iterationGap = max(iterationGap, abs(iterations[fit] - serialIterations))
		fewestIterations = min(fewestIterations, iterations[fit])
		nConverged += iterations[fit] > 0
		notFixed += NotAtNearestMean(blobs, fitLabels, nClasses)
	endfor
	Report("4 parallel fits equal the same fits run one at a time", nDiffer == 0 && iterationGap == 0, num2str(nDiffer) + " member(s) differ; iteration counts differ by up to " + num2str(iterationGap), failed)
	Report("Every fit converged to a k-means fixed point (checked member by member)", nConverged == 4 && notFixed == 0, num2str(nConverged) + " of 4 converged; " + num2str(notFixed) + " member(s) not in the class of their nearest class mean", failed)

	// The old stop after two KMeans iterations was not converged here, and converging lowers the WCSS.
	Make/FREE/D/N=(nMembers) firstLabels = convergedLabels[p][0]
	WAVE firstStart = startList[0]
	KMeans/NCLS=(nClasses)/INIT=2/INW=firstStart/DIST=2/DEAD=2/OUT=2/TER=1/TERN=2 blobs
	WAVE W_KMMembers
	Make/FREE/D/N=(nMembers) twoIterationLabels = W_KMMembers[p]
	variable wcssTwo = ClassWcss(blobs, twoIterationLabels, nClasses), wcssConverged = ClassWcss(blobs, firstLabels, nClasses)
	variable twoNotFixed = NotAtNearestMean(blobs, twoIterationLabels, nClasses)
	Report("The old two-iteration stop was not converged, and converging lowers the WCSS", fewestIterations > 3 && twoNotFixed > 0 && wcssConverged < wcssTwo, "fewest iterations " + num2str(fewestIterations) + "; " + num2str(twoNotFixed) + " member(s) not at their nearest mean after two iterations; WCSS " + num2str(wcssTwo) + " then, " + num2str(wcssConverged) + " converged", failed)
End

static Function/S Fractions(WAVE sizes, variable total)
	string text = ""
	variable i
	for (i = 0; i < numpnts(sizes); i += 1)
		text += num2str(sizes[i] / total) + " "
	endfor
	return text
End
