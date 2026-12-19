#pragma TextEncoding = "UTF-8"
#pragma rtGlobals=3				// Use modern global access method and strict wave access
#pragma IgorVersion  = 9
#pragma DefaultTab={3,20,4}		// Set default tab width in Igor Pro 9 and later
#pragma ModuleName = ATH_MagDom
#pragma version = 2.0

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

/// @module ATH_MagDom
/// @brief Tools for XMLD magnetic-domain analysis and interactive inspection.
/// @details
/// This module provides routines for fitting angular XMLD image stacks pixel by
/// pixel and for interactively inspecting the fitted phase, offset, and amplitude
/// at selected image positions.
///
/// ### Frames: camera, flipped, lab
/// - **Camera image**: the images as the microscope saves them (a raw stack). A direction a of the lab lies
///   along FoVRot - a on it: it is a mirror image of the sample as seen from the light.
/// - **Lab image**: the sample as seen from the light. It is the camera image with top and bottom swapped
///   (Flip y-axis, ImageTransform flipCols) and then turned by FoVRot, counter-clockwise as seen.
/// - **Flipped image**: the camera image with top and bottom swapped, but not turned. It is the lab image
///   turned back by FoVRot: a direction a of the lab lies along a - FoVRot on it.
/// The light's angles x of the stack (first angle, angle step) are lab angles: counted from the right,
/// positive counter-clockwise with the sample seen from the light.
///
/// ### The fit
/// Every pixel's signal I(x) is fitted with K0 + K1*cos(2*(x - K2)), by exact linear least squares (FitXMLDMap).
/// K2 is the Neel axis, a lab angle in (-90, 90] deg; K1 >= 0. With "smallest" (the signal is smallest with the
/// light along the axis) the model is K0 - K1*cos(...); the sign is an input, it can't be fitted (90 deg apart).
/// A pixel's values don't depend on how the image lies: K2 is the same lab angle on a camera, flipped or lab image.
/// Only where the pixel is, and so in which direction K2 points on screen, depends on it.
/// The maps: <stack>_map (K2, deg), <stack>_map_offset (K0), <stack>_map_amplitude (K1). Their note holds
/// "Source: <stack>", the model and "firstAngle=..., angleStep=..."; XM(N)LD interactive map inspection reads them.
/// Pixels whose beam equals that of the four corners in every layer (the empty corners of a turned stack) are NaN.
///
/// ### XM(N)LD map fitting (ATH_Launch#XMLDMapFit)
/// The dialog asks for the first angle, the angle step, FoVRot (FOVRot(deg) of the note, or the last answer)
/// and how to fit the stack:
/// - **as it is** (default): no copy and no interpolation, and the map lies on the raw images. The notes of the
///   stack and of its maps get the tag ATH_FovRotForColorWheel=<FoVRot> (ksATH_FoVRotKey) and, for a mirrored
///   stack such as a camera stack, the line "Flipped y-axis (rows)". The color wheel and the arrow map read
///   them: for a camera stack they start at FoVRot, with the angles clockwise.
/// - **flipped and turned to the lab**: the copy <stack>_lab is flipped if mirrored and turned by FoVRot
///   (bilinear interpolation, empty corners). The map's directions on screen are the lab angles themselves:
///   wheel and arrows upright.
/// A stack is taken as a camera stack unless its note, or that of w1 for an XMC(L)D stack, has the tag or says
/// "rotated by". With the tag the dialog starts with the FoVRot that is missing, a mirrored stack is flipped for
/// the lab and a flipped one is not; turned without a tag it counts as in the lab (FoVRot 0).
/// For a stack flipped outside athina, but not turned, write the tag before the fit:
///   Note w, "ATH_FovRotForColorWheel=<FoVRot>"
///
/// ### Color wheel and arrows (ATH_AngleLegend, ATH_ArrowMap)
/// A lab angle a lies along rotation + a on the image, or rotation - a after an odd number of flips (values
/// clockwise, a mirrored wheel). ATH_AngleLegend#WheelDirections reads rotation and sense from the note: it
/// starts from the last tag (rotation -FoVRot) or from the model line of a map fitted in the lab (rotation 0),
/// then follows the later lines: "Flipped" mirrors, "rotated by <angle> deg" turns. The wheel's dialog presets
/// "Colorwheel rotation" and "Rotation of positive angles"; the arrow panel sets "Angle offset" and
/// "Anti-clockwise". Only athina's own operations write these lines (Image rotation panel, Rotate image from
/// metadata, the fit); after an Igor command such as ImageTransform flipCols or ImageRotate add them by hand:
///   Note w, "Flipped y-axis (rows)"
///   Note w, "Image rotated by 30 deg"
///
/// ### Turning a fitted map
/// The values stay the lab angles, but turning a map interpolates them: along edges where the axis jumps
/// between +90 and -90 deg the pixels get wrong values (around 0), and the new corners are filled with 0,
/// which looks like data at 0 deg. To have a map in the lab frame, fit the stack again, "flipped and turned to
/// the lab", instead. Rotate image from metadata turns an image with the tag by the missing
/// FoVRot (flipping it first if mirrored); a map without the tag has no FOVRot(deg), so it asks for one and
/// flips and turns like a camera image.
///
/// ### Maps of the former fit
/// Maps fitted before 12.12.2026 used K0 + K1*sin(2*(x + K2)): their values are phases, not axes. The axis is
/// 45 - K2 (largest signal along it) or -45 - K2 (smallest). The arrow panel says "Old XMLD map: fit the
/// stack again"; the inspection still draws their sine.
///

/// @function FitXMLDMap
/// @brief Fit an angular XMLD model to every pixel in a 3D image stack.
/// @details
/// For each `(row, column)` beam in the 3D input wave, fits I(x) = K0 + s*K1*cos(2*(x - K2)) along
/// the layer axis and generates three 2D output maps: Neel axis K2 (deg), offset and amplitude.
/// The sign s is +1 if the signal is largest with the light along the Neel axis, -1 if it is smallest. It
/// is an input, not fitted: both signs give the same curve, with K2 90 deg apart.
/// The model is linear in K0, a = s*K1*sin(2*K2) and b = s*K1*cos(2*K2), so linear least squares
/// solves it exactly for every beam at once: no starting guess, no constraints, no iterations.
/// K1 = sqrt(a^2 + b^2) >= 0 and K2 = atan2(s*a, s*b)/2 in (-pi/2, pi/2].
/// The maps are NaN in the dead regions of a rotated stack (its empty corners).
/// @param wRef Wave Input 3D wave whose third dimension contains images acquired at different angles.
/// @param firstAngle (optional) Variable Optional angle in degrees assigned to the first layer. Defaults to -90.
/// @param angleStep (optional) Variable Optional angular increment in degrees between successive layers. Defaults to 15.
/// @param smallest (optional) Variable Nonzero: the signal is smallest with the light along the Neel axis (s = -1).
///        0, the default: it is largest there (s = 1).
/// @returns Variable Returns 0 on completion. Returns 1 if the input has fewer than three layers.
/// @note Creates output waves named `<input>_map`, `<input>_map_offset`, and `<input>_map_amplitude`.
///
static Function FitXMLDMap(WAVE wRef, [variable firstAngle, variable angleStep, variable smallest])
	
	/// -------------------------------------------  XMLD Map  --------------------------------------------
	///
	/// Calculates a map of the Néel axis φ by fitting I(x) = A + B·cos(2(x − φ)) to every beam
	/// (pixel) along the *z*-axis of a 3-D wave containing XMLD images acquired at different x-ray
	/// inclination angles.
	///
	/// ### Parameters
	/// | Name           | Type     | Default| Description                                                                                           |
	/// |-------------   |----------|--------|-------------------------------------------------------------------------------------------------------|
	/// | **wRef**       | WAVE     |    -   | 3-D wave whose *z* dimension lists the inclination angles in ascending order (typically −90° to +90°) |
	/// | **firstAngle** | variable | −90 °  | Inclination (degrees) corresponding to the first plane of the stack                                   |
	/// | **angleStep**  | variable |  15 °  | Angular increment (degrees) between successive *z* planes                                             |
	/// | **smallest**   | variable |  0     | Nonzero: the signal is smallest with the light along the Néel axis; 0: largest                        |
	///
	/// Note: You have to set the firstAngle correctly if you want to have the spin axis for θ = 0 along the x-axis.
	/// 
	///
	/// Update 08.12.2026: exact linear least squares replaces the FuncFit fit, which left about 11 % of
	/// pixels at a wrong phase (single starting phase and the K1 > 1e-3 limit).
	/// φ is a lab angle, as the light's angles are, whatever way the images lie. On a stack in the lab frame it is
	/// the direction on the map, counter-clockwise from the right; on a camera stack that direction is FoVRot - φ.
	/// The stack's note says how it lies (ATH_Launch#XMLDMapFit), and the maps' notes repeat it for the color
	/// wheel and the arrows.
	///
	/// Update 12.12.2026: cosine instead of sine, so that φ is the Néel axis itself. It is a lab angle, as the
	/// light's x: anticlockwise with the sample seen from the light. The maps of the former fit, sin(2(x + φ)),
	/// hold a phase: there the axis is 45° − φ, or −45° − φ if the signal is smallest with the light along it.
	
	variable firstAngleRad = ParamIsDefault(firstAngle) ? -90 * pi/180 : firstAngle * pi/180
	variable angleStepRad = ParamIsDefault(angleStep) ? 15 * pi/180 : angleStep * pi/180
	variable signK1 = (ParamIsDefault(smallest) || !smallest) ? 1 : -1 // -1: smallest signal with the light along the axis
	variable rows = DimSize(wRef, 0), cols = DimSize(wRef, 1), layers = DimSize(wRef, 2)
	if(layers < 3) // three coefficients need at least three angles
		return 1
	endif
	DFREF dfr = GetDataFolderDFR() // the maps are written here
	string baseNameStr = NameOfWave(wRef) + "_map", mapNameStr = CreateDataObjectName(dfr, baseNameStr, 1, 0, 1)
	variable i // _offset or _amplitude left from a deleted map: take the next number free for all three
	for(i = 0; WaveExists($(mapNameStr + "_offset")) || WaveExists($(mapNameStr + "_amplitude")); i += 1)
		mapNameStr = SelectString(WaveExists($(baseNameStr + num2istr(i))), baseNameStr + num2istr(i), mapNameStr)
	endfor

	// Design matrix: one row per angle, columns 1, sin(2x), cos(2x)
	Make/FREE/D/N=(layers) xScale = firstAngleRad + p * angleStepRad
	Make/FREE/D/N=(layers, 3) designW
	designW[][0] = 1
	designW[][1] = sin(2 * xScale[p])
	designW[][2] = cos(2 * xScale[p])
	MatrixOP/FREE solverW = inv(designW^t x designW) x designW^t // (D^t D)^-1 D^t, 3 x layers

	// One beam per row; K0, a and b of every beam in one product
	MatrixOP/FREE beamsW = fp64(wRef)
	Redimension/E=1/N=(rows*cols, layers) beamsW
	MatrixOP/FREE coefW = beamsW x solverW^t
	// A beam with NaN or INF values comes out NaN: fit its finite values only, as FuncFit does
	Make/FREE/N=(rows*cols) dummy
	MultiThread dummy = numtype(coefW[p][0]) ? ATH_MagDom#XMLDLinearFit_Worker(beamsW, p, designW, coefW) : 0
	// No axis in the dead regions a rotation leaves: if the beams in the image's four corners are the same in
	// every layer, they are empty, and so is every beam like them
	if(SameBeam(beamsW, 0, rows - 1) && SameBeam(beamsW, 0, rows*(cols - 1)) && SameBeam(beamsW, 0, rows*cols - 1))
		MultiThread dummy = ATH_MagDom#SameBeam(beamsW, 0, p)
		coefW = dummy[p] ? NaN : coefW[p][q]
	endif

	Make/FREE/D/N=(rows*cols, 3) fitCoeff
	fitCoeff[][0] = coefW[p][0]
	fitCoeff[][1] = sqrt(coefW[p][1]^2 + coefW[p][2]^2)
	fitCoeff[][2] = 0.5 * atan2(signK1 * coefW[p][1], signK1 * coefW[p][2])
	fitCoeff[][2] = (fitCoeff[p][2] <= -pi/2) ? fitCoeff[p][2] + pi : fitCoeff[p][2] // keep (-pi/2, pi/2]

	// Produce the output waves
	Redimension/E=1/N=(rows, cols, 3) fitCoeff
	MatrixOP $(mapNameStr+"_offset") = layer(fitCoeff,0)
	MatrixOP $(mapNameStr+"_amplitude") = layer(fitCoeff,1)
	MatrixOP $mapNameStr = layer(fitCoeff,2)*57.29577951308232 // From rad to deg
	// Add metadata. Keep "firstAngle=" and "angleStep=" comma-separated: the inspection launcher reads them.
	// The inspection plot reads the model too.
	string metadata = "Source: "+ GetWavesDataFolder(wRef,2)
	variable rotation, ccw
	[rotation, ccw] = ATH_AngleLegend#WheelDirections(note(wRef))
	if(rotation != 0 || !ccw) // a stack flipped back is mirrored: as a tag flipped once more
		metadata += "\n" + ksATH_FoVRotKey + "=" + num2str(ccw ? -rotation : rotation) + SelectString(ccw, "\nFlipped y-axis (rows)", "")
	endif
	metadata += "\nModel: K0 " + SelectString(signK1 > 0, "-", "+") + " K1*cos(2*(x - K2)), linear least squares. "
	metadata += "K2 is the Neel axis (lab angle). Function parameters: firstAngle="+num2str(firstAngleRad*180/pi)+" ,angleStep="+num2str(angleStepRad*180/pi)
	Note $mapNameStr, metadata
	Note $(mapNameStr+"_offset"), metadata
	Note $(mapNameStr+"_amplitude"), metadata
	// Restore scaling
	CopyScales wRef, $mapNameStr, $(mapNameStr+"_offset"), $(mapNameStr+"_amplitude")
	return 0
End

/// @function XMLDLinearFit_Worker
/// @brief Least squares on the finite values of beam j only (K0, a, b into row j of coefW).
ThreadSafe static Function XMLDLinearFit_Worker(WAVE beamsW, variable j, WAVE designW, WAVE coefW)
	MatrixOP/FREE yW = row(beamsW, j)^t
	variable n = numpnts(yW)
	Make/FREE/D/N=(n) useW = (numtype(yW[p]) == 0)
	if(sum(useW) < 3)
		coefW[j][] = NaN
		return 0
	endif
	Make/FREE/D/N=(n) yzW = useW[p] ? yW[p] : 0
	Make/FREE/D/N=(n, 3) dzW = useW[p] ? designW[p][q] : 0
	MatrixOP/FREE cW = inv(dzW^t x dzW) x dzW^t x yzW
	coefW[j][] = cW[q]
	return 0
End

/// @function SameBeam
/// @brief 1 if the beams i and j (rows of beamsW) have the same value in every layer, 0 if not or with NaN.
ThreadSafe static Function SameBeam(WAVE beamsW, variable i, variable j)
	variable k, n = DimSize(beamsW, 1)
	for(k = 0; k < n; k += 1)
		if(!(beamsW[i][k] == beamsW[j][k])) // NaN equals nothing
			return 0
		endif
	endfor
	return 1
End


/// Helping functions moved from ATH_Cursors
/// Beam fitting map
/// Generic interaction using a cursor and a CallbackFunction

/// @function InteractiveXMLDFitInspection
/// @brief Launch interactive inspection of an XMLD fit map.
/// @details
/// Displays the fitted map and opens a companion plot window. Moving cursor `J`
/// over the image updates the beam profile and overlayed fit curve for the selected pixel.
/// @param wSrc Wave Source 3D XMLD image stack used to extract beam profiles.
/// @param wRef Wave 2D phase map produced by `FitXMLDMap`.
/// @param firstAngle (optional) Variable Optional first angle in degrees for the source stack. Defaults to -90.
/// @param angleStep (optional) Variable Optional angle increment in degrees. Defaults to 15.
/// @returns Variable Returns 0 on completion.
///
static Function InteractiveXMLDFitInspection(WAVE wRef,[variable firstAngle, variable angleStep,
				 variable noTopGraph])
	/// Interactive operation using a callback function
	/// ATH_Cursors#CursorCallBack(WAVE wSrc, WAVE wRef, variable p0, variable q0)
	//
	// WAVE wRef - Wave calculated using CalculateXMLDMap
	//
	// WAVE wSrc is read from wRef wavenote
	variable firstAngleRad = ParamIsDefault(firstAngle) ? -90 * pi/180 : firstAngle * pi/180
	variable angleStepRad = ParamIsDefault(angleStep) ? 15 * pi/180 : angleStep * pi/180
	
	string winNameStr
	if(noTopGraph)
		winNameStr = ATH_Display#NewImg(wRef) // NewImg returns the window name
	else
		winNameStr = WinName(0, 1, 1)
	endif
	string plotNameStr = GetUserData(winNameStr, "", "MyiplotWin")
	if(!cmpstr(GetUserData(winNameStr, "", "MyiCursorWin"), winNameStr) && WinType(plotNameStr) == 1) // already open
		DoWindow/F $plotNameStr
		return 0
	endif
	string imgNameTopGraphStr = ATH_Graph#TopImageName(grfName=winNameStr)
	variable nrows = DimSize(wRef, 0)
	variable ncols = DimSize(wRef, 1)
	string axisX, axisY
	[axisX, axisY] = ATH_Graph#GetAxes(grfName=winNameStr)
	GetAxis/W=$winNameStr/Q $axisX
	variable midX = 0.5 * (V_min + V_max)
	GetAxis/W=$winNameStr/Q $axisY
	variable midY = 0.5 * (V_min + V_max)	
	Cursor/W=$winNameStr/I/C=(65535,65535,0)/S=1/N=1 J $imgNameTopGraphStr midX, midY
	// Make folder in database
	string dfrStr = "root:Packages:ATH_DataFolder:iCursorAction:" + winNameStr // one per window: two maps can have the same name
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(dfrStr) // Root folder here
	// Store globals
	string/G dfr:gATH_wRefPath = GetWavesDataFolder(wRef, 2)
	string sourceStr
	SplitString/E="Source:[ \\t]*([^\\r\\n]+)" note(wRef), sourceStr
	string/G dfr:gATH_wSrcPath = TrimString(sourceStr)
	variable/G dfr:gATH_firstAngleRad = firstAngleRad
	variable/G dfr:gATH_angleStepRad = angleStepRad
	// Hook and metadata
	SetWindow $winNameStr, hook(MyiCursorActionHook) = ATH_MagDom#iCursorUsingCallbackHookFunction // Set the hook
	SetWindow $winNameStr, userdata(MyiCursorWin) = winNameStr
	SetWindow $winNameStr, userdata(ATH_iCursorDFR) = dfrStr
	Display/N=$(winNameStr + "_iFitPlot")/K=1	
	SetWindow $(winNameStr + "_iFitPlot"), userdata(ParentImageWindow) = winNameStr
	SetWindow $(winNameStr + "_iFitPlot"), hook(fitFunctionGraph) = ATH_MagDom#FitFunctionGraph		
	SetWindow $winNameStr, userdata(MyiplotWin) = winNameStr + "_iFitPlot"
	DoWindow/F $winNameStr	
	return 0
End

static Function FitFunctionGraph(STRUCT WMWinHookStruct &s)
	variable hookResult = 0
	string winNameStr = GetUserData(s.winName, "", "ParentImageWindow")
	//Get the parent window
	switch(s.eventCode)
		case 2:
			if(WinType(winNameStr) == 1) // otherwise the image window's own kill handler cleans up
				// This plot has no image: take this inspection's folder from the image window
				string dfrStr = GetUserData(winNameStr, "", "ATH_iCursorDFR")
				SetWindow $winNameStr, hook(MyiCursorActionHook) = $"" // it should be first, avoid triggering the callback!
				Cursor/K/W=$winNameStr J			
				if(strlen(dfrStr)) // kill it once this window is gone: its waves are in use until then
					Execute/P/Q/Z "KillDataFolder/Z " + dfrStr
				endif
			endif
			break
	endswitch
	return hookResult       // 0 if nothing done, else 1
End

/// @function iCursorUsingCallbackHookFunction
/// @brief Window hook for interactive XMLD fit inspection.
/// @details
/// Handles window close, cursor movement, and keyboard events for the interactive
/// XMLD inspection workflow.
/// @param s Struct Igor window hook structure supplied by the event system.
/// @returns Variable Hook return code. Returns 1 when the event is handled, otherwise 0.
///
static Function iCursorUsingCallbackHookFunction(STRUCT WMWinHookStruct &s)
	variable hookResult = 0
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(s.winName, "", "ATH_iCursorDFR"))
	string plotNameStr = GetUserData(s.winName, "", "MyiplotWin")
	SVAR/Z/SDFR=dfr gATH_wRefPath, gATH_wSrcPath
	switch(s.eventCode)
		case 2:
			KillWindow/Z $plotNameStr
			KillDataFolder/Z dfr
			break
		case 7: // cursor moved
			if(!cmpstr(s.cursorName, "J") && SVAR_Exists(gATH_wRefPath) && SVAR_Exists(gATH_wSrcPath))
				WAVE/Z wRef = $gATH_wRefPath
				WAVE/Z wSrc = $gATH_wSrcPath
				if(WaveExists(wRef) && WaveExists(wSrc)) // the source stack may have been renamed or killed
					CursorCallBack(s.winName, wSrc, wRef, s.pointNumber, s.ypointNumber) // Function using row, column
				endif
			endif
			//hookResult = 1
			break
	endswitch
	return hookResult       // 0 if nothing done, else 1
End

/// @function CursorCallBack
/// @brief Update the fit-inspection plot for the selected pixel.
/// @details
/// Extracts the beam profile at `(p0, q0)`, reconstructs the fitted angular dependence
/// from the stored fit maps, and redraws the inspection plot.
/// @param winNameStr String Window with the map, where the cursor moved.
/// @param wSrc Wave Source 3D XMLD image stack.
/// @param wRef Wave Phase map returned by `FitXMLDMap`.
/// @param p0 Variable Row index of the selected pixel.
/// @param q0 Variable Column index of the selected pixel.
/// @returns Variable Returns 0 on completion.
///
static Function CursorCallBack(string winNameStr, WAVE wSrc, WAVE wRef, variable p0, variable q0)
	
	DFREF dfr = $GetUserData(winNameStr, "", "ATH_iCursorDFR")
	DFREF wdfr = GetWavesDataFolderDFR(wRef)
	string plotNameStr = GetUserData(winNameStr, "", "MyiplotWin")
	NVAR/SDFR=dfr gATH_firstAngleRad, gATH_angleStepRad
	
	MatrixOP/O dfr:cursorBeamProfile = beam(wSrc, p0, q0)
	WAVE wOff = wdfr:$(NameOfWave(wRef)+"_offset")
	WAVE wA = wdfr:$(NameOfWave(wRef)+"_amplitude")
	Make/O dfr:fitPlotW /WAVE=wsin2x // 128 points, that's why SetScale/I
	variable lastAngleRad = gATH_firstAngleRad + gATH_angleStepRad * (numpnts(dfr:cursorBeamProfile)-1)
	SetScale/I x, gATH_firstAngleRad, lastAngleRad, wsin2x, dfr:cursorBeamProfile
	variable x0 = wOff[p0][q0]
	variable A = wA[p0][q0]
	variable phase = wRef[p0][q0] // in degrees!
	// N.B: Change here if you change the fitting function
	string modelStr = note(wRef)
	if(strsearch(modelStr, "K1*cos(2*(x - K2))", 0) >= 0) // phase is the Neel axis
		A = (strsearch(modelStr, "K0 + K1", 0) >= 0) ? A : -A // largest or smallest signal with the light along it
		wsin2x = x0 + A * cos(2*(x - phase*0.01745329)) // Phase to rad
	else // map of the former fit, K0 + K1*sin(2*(x + K2))
		wsin2x = x0 + A * sin(2*(x + phase*0.01745329)) // Phase to rad
	endif
	RemoveFromGraph/W=$plotNameStr/ALL
	AppendToGraph/W=$plotNameStr dfr:cursorBeamProfile
	ModifyGraph/W=$plotNameStr mode(cursorBeamProfile)=3,marker(cursorBeamProfile)=19,msize(cursorBeamProfile)=4
	AppendToGraph/W=$plotNameStr wsin2x 
	ModifyGraph/W=$plotNameStr lsize(fitPlotW)=2,rgb(fitPlotW)=(1,16019,65535)
	TextBox/W=$plotNameStr/C/F=0/N=phaseTag "\\Z16φ="+num2str(phase)		
	return 0
End

/// @function SortMapPerPolarAngle
/// @brief Reorder an angular map by increasing polar angle. Work
/// for XMLD maps with an 180 deg angular range.
/// @param wRef Angular map (2D) whose rows are reordered in place (in a duplicate).
/// @param angle start angle.
/// @param step angle step.
/// @param nBins Number of bins.
/// @returns Zero after completing the operation.
static Function SortMapPerPolarAngle(WAVE wRef, variable angle, variable step, variable nBins)
	// Sort spin axis angles to create a polar plot
	// ATH_MagDom#SortMapPerPolarAngle(w_map, -90, 10, 18)
	Duplicate/FREE wRef, hist
	Redimension/N=(DimSize(wRef,0)*DimSize(wRef,1)) hist
	Histogram/B={angle, step, nBins}/DEST=ath__hist hist
	Duplicate/FREE ath__hist, ath__hist_copy
	string waveNameStr = CreateDataObjectName(GetDataFolderDFR(), NameofWave(wRef)+"_polarHist", 1, 0 ,1)
	Concatenate/NP=0 {ath__hist,ath__hist_copy}, $waveNameStr
	KillWaves ath__hist
	return 0
End