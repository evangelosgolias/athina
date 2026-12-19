#pragma TextEncoding = "UTF-8"
#pragma rtGlobals    = 3		
#pragma DefaultTab	= {3,20,4}			// Set default tab width in Igor Pro 9 and late
#pragma IgorVersion  = 9
#pragma ModuleName = ATH_PlaneZProfile
#pragma version = 1.3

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

/// @module ATH_PlaneZProfile
/// @brief Module ATH_PlaneZProfile.
/// @details
/// This module belongs to the ATH Igor Pro toolkit and contains procedures
/// related to ATH PlaneZProfile functionality.


/// @function MainMenu
/// @brief Launch the plane z-profile tool for the active stack.
/// @details
/// User selected a wave, check if it's 3d name to the windows hook to kill the plot after completion.
/// @returns Igor status code: zero on completion; nonzero reports cancellation, invalid input, or failure.
static Function MainMenu()

	string winNameStr = WinName(0, 1, 1)
	string imgNameTopGraphStr = StringFromList(0, ImageNameList(winNameStr, ";"),";")

	if(!strlen(imgNameTopGraphStr))
		print "No image in top graph."
		return -1
	endif
	
	WAVE w3dref = ImageNameToWaveRef("", imgNameTopGraphStr) // full path of wave
	string LinkedPlotStr = GetUserData(winNameStr, "", "ATH_LinkedWinImagePPZ")
	if(strlen(LinkedPlotStr))
		DoWindow/F $LinkedPlotStr
		return 0
	endif

	// The tool sets the stack to pixel scaling while it is open and restores it on close:
	// allow one plane profile per wave, or a second one would restore pixel scaling for good.
	DFREF ppzDFR = $"root:Packages:ATH_DataFolder:ImagePlaneProfileZ"
	if(DataFolderRefStatus(ppzDFR))
		variable i, nDF = CountObjectsDFR(ppzDFR, 4)
		for(i = 0; i < nDF; i++)
			DFREF iDFR = ppzDFR:$(GetIndexedObjNameDFR(ppzDFR, 4, i))
			SVAR/Z/SDFR=iDFR gATH_ImagePathname, gATH_WindowNameStr
			if(SVAR_Exists(gATH_ImagePathname) && SVAR_Exists(gATH_WindowNameStr))
				WAVE/Z wOpen = ProfiledStack(iDFR) // the stack may have been renamed
				if(WaveExists(wOpen) && WaveRefsEqual(wOpen, w3dRef) && WinType("ATH_ImagePlaneZProf_" + gATH_WindowNameStr))
					print "A plane profile of " + NameOfWave(w3dRef) + " is already open (" + gATH_WindowNameStr + ")."
					return -1
				endif
			endif
		endfor
	endif

	// User selected a wave, check if it's 3d
	if(WaveDims(w3dRef) == 3) // if it is a 3d wave
		DFREF dfr = InitialiseFolder()
		variable nrows = DimSize(w3dRef,0)
		variable ncols = DimSize(w3dRef,1)
		Cursor/I/C=(65535,0,0,65535)/S=1/P/N=1 G $imgNameTopGraphStr round(0.9 * nrows/2), round(1.1 * ncols/2)
		Cursor/I/C=(65535,0,0,65535)/S=1/P/N=1 H $imgNameTopGraphStr round(1.1 * nrows/2), round(0.9 * ncols/2)
		InitialiseGraph(dfr)
		DrawMarkedLines(winNameStr, 0, 1, 0, 1) // lines of an earlier profile: the stack is in pixels now
		SetWindow $winNameStr, hook(MyImagePlaneProfileZHook) = ATH_PlaneZProfile#CursorHookFunction // Set the hook
		SetWindow $winNameStr userdata(ATH_LinkedWinImagePPZ) = "ATH_ImagePlaneZProf_" + winNameStr // Name of the plot we will make, used to communicate the
		SetWindow $winNameStr userdata(ATH_rootdfrStr) = GetDataFolder(1, dfr)
		// name to the windows hook to kill the plot after completion
	else
		Abort "Plane profile operation needs a stack."
	endif
	return 0
End

/// @function InitialiseFolder
/// @brief Create and initialize state for a plane-averaged z profile.
/// @returns Reference to the resulting data folder.
static Function/DF InitialiseFolder()
	/// All initialisation happens here. Folders, waves and local/global variables
	/// needed are created here. Use the 3D wave in top window.

	string winNameStr = WinName(0, 1, 1)
	string imgNameTopGraphStr = StringFromList(0, ImageNameList(winNameStr, ";"),";")
	WAVE imgWaveRef = ImageNameToWaveRef("", imgNameTopGraphStr) // full path of wave

	string msg // Error reporting
	if(!strlen(imgNameTopGraphStr)) // we do not have an image in top graph
		Abort "No image in top graph. Start the line profile with an image or image stack in top window."
	endif
	
	if(WaveDims(imgWaveRef) != 2 && WaveDims(imgWaveRef) != 3)
		sprintf msg, "Plane profile operation needs a stack.  Wave %s is in top window", imgNameTopGraphStr
		Abort msg
	endif
	
	if(stringmatch(AxisList(winNameStr),"*bottom*")) // Check if you have a NewImage left;top axes
		sprintf msg, "Reopen as Newimage %s", imgNameTopGraphStr
		KillWindow $winNameStr
		NewImage/K=1/N=$winNameStr imgWaveRef
		ModifyGraph/W=$winNameStr width={Plan,1,top,left}
	endif

    DFREF rootDF = $("root:Packages:ATH_DataFolder:ImagePlaneProfileZ:")
    // ImageNameList quotes liberal names; CreateDataObjectName needs the plain name
    string UniqueimgNameTopGraphStr = CreateDataObjectName(rootDF, NameOfWave(imgWaveRef), 11, 0, 1)
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF("root:Packages:ATH_DataFolder:ImagePlaneProfileZ:" + PossiblyQuoteName(UniqueimgNameTopGraphStr)) // Root folder here

	variable nrows = DimSize(imgWaveRef, 0)
	variable ncols = DimSize(imgWaveRef, 1)
	variable nlayers = DimSize(imgWaveRef,2)
	variable p1 = round(0.9 * nrows/2)
	variable q1 = round(1.1 * ncols/2)
	variable p2 = round(1.1 * nrows/2)
	variable q2 = round(0.9 * ncols/2)
	variable dx = DimDelta(imgWaveRef, 0)
	variable dy = DimDelta(imgWaveRef, 1)
	variable dz = DimDelta(imgWaveRef, 2)
	variable x0 = DimOffset(imgWaveRef, 0)
	variable y0 = DimOffset(imgWaveRef, 1)
	variable z0 = DimOffset(imgWaveRef, 2)			
	variable NxGH = round(sqrt((p1-p2)^2+(q1-q2)^2)) + 1 // one sample per pixel, G and H included
	
	string/G dfr:gATH_imgNameTopWindowStr = imgNameTopGraphStr
	string/G dfr:gATH_WindowNameStr = winNameStr
	string/G dfr:gATH_ImagePathname = GetWavesDataFolder(imgWaveRef, 2)
	string/G dfr:gATH_ImagePath = GetWavesDataFolder(imgWaveRef, 1)
	string/G dfr:gATH_ImageNameStr = NameOfWave(imgWaveRef)
	variable/G dfr:gATH_nLayers =  DimSize(imgWaveRef,2)
	variable/G dfr:gATH_Nx = NxGH // Startup value
	variable/G dfr:gATH_Ny = nlayers
	variable/G dfr:gATH_C1x = p1
	variable/G dfr:gATH_C1y = q1
	variable/G dfr:gATH_C2x = p2
	variable/G dfr:gATH_C2y = q2
	//Restore scale of original wave
	variable/G dfr:gATH_x0 = x0
	variable/G dfr:gATH_dx = dx
	variable/G dfr:gATH_y0 = y0
	variable/G dfr:gATH_dy = dy
	variable/G dfr:gATH_z0 = z0
	variable/G dfr:gATH_dz = dz
	// Flush scales here
	SetScale/P x, 0, 1, imgWaveRef
	SetScale/P y, 0, 1, imgWaveRef
	SetScale/P z, 0, 1, imgWaveRef		
	// Set the default scale if there is one already. The y axis (energy) always follows the z scale.
	variable/G dfr:gATH_Ystart = z0
	variable/G dfr:gATH_Yend = z0 + (nlayers - 1) * dz
	// x axis of the profile: 0 uses the scale of the stack, 1 uses gATH_Xfactor per pixel (see SetScaleButton)
	variable/G dfr:gATH_userScale = 0
	variable/G dfr:gATH_Xfactor = 1
	
	// Switches and indicators
	variable/G dfr:gATH_PlotSwitch = 1
	variable/G dfr:gATH_MarkLinesSwitch = 1
	variable/G dfr:gATH_profileWidth = 1	
	variable/G dfr:gATH_OverrideNx = 0
	variable/G dfr:gATH_OverrideNy = 0
	// Misc
	variable/G dfr:gATH_colorcnt = 0
	return dfr
End

/// @function InitialiseGraph
/// @brief Initialize the graph used by the plane z-profile tool.
/// @details
/// Here we will create the profile plot and graph and plot the profile.
/// @param dfr Reference to the data folder to inspect or modify.
/// @returns Zero after completing the operation.
static Function InitialiseGraph(DFREF dfr)
	/// Here we will create the profile plot and graph and plot the profile
	string plotNameStr = "ATH_ImagePlaneZProf_" + GetDataFolder(0, dfr)
	if (WinType(plotNameStr) == 0) // line profile window is not displayed
		CreatePanel(dfr)
	else
		DoWindow/F $plotNameStr // if it is bring it to the FG
	endif
	return 0
End

/// @function CreatePanel
/// @brief Create panel.
/// @details
/// Not good idea to use it now as long as the "i" options interferes with the ControlBar of the profilert.
/// @param dfr Reference to the data folder to inspect or modify.
/// @returns Zero after completing the operation.
static Function CreatePanel(DFREF dfr)
	string rootFolderStr = GetDataFolder(1, dfr)
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(rootFolderStr)
	SVAR/SDFR=dfr gATH_WindowNameStr
	SVAR/SDFR=dfr gATH_ImagePathname
	NVAR/Z C1x = dfr:gATH_C1x
	NVAR/Z C1y = dfr:gATH_C1y
	NVAR/Z C2x = dfr:gATH_C2x
	NVAR/Z C2y = dfr:gATH_C2y
	NVAR/Z Nx = dfr:gATH_Nx
	NVAR/Z Ny = dfr:gATH_Ny
	NVAR/Z dz = dfr:gATH_dz 
	NVAR/Z nLayers = dfr:gATH_nLayers
	NVAR/Z profileWidth = dfr:gATH_profileWidth		
	NVAR/Z PlotSwitch = dfr:gATH_PlotSwitch	
	NVAR/Z MarkLinesSwitch = dfr:gATH_MarkLinesSwitch
	NVAR/Z OverrideNx = dfr:gATH_OverrideNx
	NVAR/Z OverrideNy = dfr:gATH_OverrideNy
	string grfname = "ATH_ImagePlaneZProf_" + gATH_WindowNameStr
	ExtractProfile(dfr) // creates and scales M_ExtractedSurface
	ATH_Display#NewImg(dfr:M_ExtractedSurface, grfname = grfname)
	// Not good idea to use it now as long as the "i" options interferes with the ControlBar of the profilert
	// Fix it? ATH_Display#NewImg(dfr:M_ExtractedSurface, grfname = grfname)
	SetAxis/A left
	ModifyGraph/W=$grfname width = 350, height = 470
	Execute/P/Q "ModifyGraph width=0,height=0"
	ModifyGraph/Z cbRGB=(65535,65534,49151)

	SetProfileXRange(dfr)
	ControlBar/W=$grfname 100	
	AutoPositionWindow/E/M=0/R=$gATH_WindowNameStr
		
	SetWindow $grfname userdata(ATH_rootdfrStr) = rootFolderStr // pass the dfr to the button controls
	SetWindow $grfname userdata(ATH_targetGraphWin) = "ATH_ImagePlaneProfileZ_" + gATH_WindowNameStr 
	SetWindow $grfname userdata(ATH_LinkedWinImageSource) = gATH_WindowNameStr 	
	SetWindow $grfname, hook(MyImagePlaneProfileZHook) = ATH_PlaneZProfile#GraphHookFunction// Set the hook

	SetVariable setNx,pos={10,5},size={85,20.00},title="N\\Bx", fSize=14,fColor=(65535,0,0),value=Nx,limits={1,inf,1},proc=ATH_PlaneZProfile#SetVariableNx,win=$grfName	
	SetVariable setNy,pos={97,5},size={70,20.00},title="N\\By", fSize=14,fColor=(65535,0,0),value=Ny,limits={1,inf,1},proc=ATH_PlaneZProfile#SetVariableNy,win=$grfName	

	SetVariable profileWidth,pos={170,31.00},size={115,30.00},title="Width (px)", fSize=14,fColor=(65535,0,0),value=profileWidth,limits={1,51,1},proc=ATH_PlaneZProfile#SetVariableProfileWidth

	Button SetScaleButton,pos={180,6},size={70.00,20.00},title="Set Scale",valueColor=(1,12815,52428),help={"Scale X, Y coordinates. "+\
	"Place markers and press button. Then set X and Y scales as intervals (Xmin, Xmax)"},proc=ATH_PlaneZProfile#SetScaleButton,win=$grfName	
	Button SaveProfileButton,pos={260.00,6},size={90.00,20.00},title="Save Profile",valueColor=(1,12815,52428),help={"Save displayed image profile"},proc=ATH_PlaneZProfile#SaveProfileButton,win=$grfName	
	CheckBox DisplayProfiles,pos={10,65},size={98.00,17.00},title="Display Profiles",fSize=13,value=PlotSwitch,side=1,proc=ATH_PlaneZProfile#CheckboxPlotProfile,win=$grfName	
	CheckBox OverrideNx,pos={10,35},size={86.00,17.00},title="Override: N\\Bx",fSize=13,fColor=(65535,0,0),value=OverrideNx,side=1,proc=ATH_PlaneZProfile#OverrideNx,win=$grfName	
	CheckBox OverrideNy,pos={110,35},size={86.00,17.00},title="N\\By",fSize=13,fColor=(65535,0,0),value=OverrideNy,side=1,proc=ATH_PlaneZProfile#OverrideNy,win=$grfName	

	ValDisplay GcoordX title="G\\Bx:",pos={150,55},size={80,10},value=_NUM:NaN,fSize=13,help={"Scaled X value of the G cursor"},win=$grfName
	ValDisplay GcoordY title="G\\By:",pos={230,55},size={80,10},value=_NUM:NaN,fSize=13,help={"Scaled Y value of the G cursor"},win=$grfName	
	ValDisplay HcoordX title="H\\Bx:",pos={150,75},size={80,10},value=_NUM:NaN,fSize=13,help={"Scaled X value of the H cursor"},win=$grfName
	ValDisplay HcoordY title="H\\By:",pos={230,75},size={80,10},value=_NUM:NaN,fSize=13,help={"Scaled Y value of the H cursor"},win=$grfName		
	ValDisplay normGH title="",pos={320,65},size={50,10},format="%.2f",value=_NUM:NaN,fSize=13,help={"GH norm"},win=$grfName		

	return 0
End

/// @function ProfiledStack
/// @brief The stack of a plane profile, also after it was renamed or moved to another data folder.
/// @details
/// If nothing is at the stored path, the stack is the image of the source graph, which follows the wave. It
/// must have the layers of the profiled stack and the pixel scaling of the open tool. Its path is stored.
/// @param dfr Data folder of the plane profile.
/// @returns The stack, or a null reference if it is not found.
static Function/WAVE ProfiledStack(DFREF dfr)
	SVAR/SDFR=dfr gATH_ImagePathname, gATH_ImageNameStr, gATH_WindowNameStr
	NVAR/SDFR=dfr gATH_nLayers
	WAVE/Z w3dRef = $gATH_ImagePathname
	if(WaveExists(w3dRef))
		return w3dRef
	endif
	if(WinType(gATH_WindowNameStr) != 1)
		return $""
	endif
	WAVE/Z wImg = ImageNameToWaveRef(gATH_WindowNameStr, StringFromList(0, ImageNameList(gATH_WindowNameStr, ";")))
	if(!WaveExists(wImg))
		return $""
	endif
	if(DimSize(wImg, 2) != gATH_nLayers || DimDelta(wImg, 0) != 1 || DimDelta(wImg, 1) != 1 || DimDelta(wImg, 2) != 1)
		return $""
	endif
	gATH_ImagePathname = GetWavesDataFolder(wImg, 2)
	gATH_ImageNameStr = NameOfWave(wImg)
	return wImg
End

/// @function RestoreStackScale
/// @brief Give the stack the scaling back that it had before the plane profile was opened.
/// @param dfr Data folder of the plane profile.
/// @returns Zero, or 1 if the stack is not found: its scaling is printed instead.
static Function RestoreStackScale(DFREF dfr)
	NVAR/SDFR=dfr gATH_x0, gATH_dx, gATH_y0, gATH_dy, gATH_z0, gATH_dz
	WAVE/Z w3dRef = ProfiledStack(dfr)
	if(!WaveExists(w3dRef))
		SVAR/SDFR=dfr gATH_ImagePathname
		printf "Plane profile: %s not found, its scaling is not restored. Offset, step: x %.10g, %.10g; y %.10g, %.10g; z %.10g, %.10g\r", gATH_ImagePathname, gATH_x0, gATH_dx, gATH_y0, gATH_dy, gATH_z0, gATH_dz
		return 1
	endif
	SetScale/P x, gATH_x0, gATH_dx, w3dRef
	SetScale/P y, gATH_y0, gATH_dy, w3dRef
	SetScale/P z, gATH_z0, gATH_dz, w3dRef
	return 0
End

/// @function ExtractProfile
/// @brief Extract the plane through the cursors G and H, averaged over the profile width.
/// @details
/// The cursor hook, the panel and the Nx, Ny, Width and Set Scale controls all call this
/// function, so that they give the same averaging and the same axes.
///
/// Width: the planes are parallel to GH, 1 px apart and centered on it. The shift goes across the
/// line, along the unit vector normal to GH, so no special case is needed for horizontal or
/// vertical lines. The plane on GH is always one of them:
///   odd width, e.g. 3:  -1, 0, 1 px, equal weights
///   even width, e.g. 4: -2, -1, 0, 1, 2 px, the two outer planes count half
/// With planes at -1.5, -0.5, 0.5, 1.5 px for an even width, all of them miss the image when G or H
/// is at a corner, and the end of the profile is empty.
///
/// NaN: extractSurface returns NaN outside the stack. The mean at each point uses only the planes
/// that have a value there, so a band crossing the edge of the image is still averaged. A point
/// is NaN only when it is NaN in all planes.
///
/// End points: extractSurface does not sample the far corners of the plane, see FarCorner. The
/// corners are moved outwards so that the last column is at H and the last row at the last layer.
///
/// Scales: the stack has pixel scaling while the tool is open, so G and H are in pixels.
/// The length of the x axis does not depend on Nx.
/// @param dfr Data folder of the plane profile.
/// @returns Zero if M_ExtractedSurface was updated, 1 if there is nothing to extract (e.g. G and H overlap).
static Function ExtractProfile(DFREF dfr)
	NVAR/SDFR=dfr gATH_C1x, gATH_C1y, gATH_C2x, gATH_C2y, gATH_nLayers
	NVAR/SDFR=dfr gATH_Nx, gATH_Ny, gATH_OverrideNx, gATH_OverrideNy
	NVAR/SDFR=dfr gATH_dx, gATH_dy, gATH_Xfactor, gATH_Ystart, gATH_Yend
	WAVE/Z w3dRef = ProfiledStack(dfr)
	variable normGH = sqrt((gATH_C2x - gATH_C1x)^2 + (gATH_C2y - gATH_C1y)^2) // in pixels
	if(!WaveExists(w3dRef) || !(normGH > 0)) // also true for NaN
		return 1
	endif
	// These two are missing in experiments saved with an older panel open
	string dfrStr = GetDataFolder(1, dfr)
	variable width = NumVarOrDefault(dfrStr + "gATH_profileWidth", 1)
	variable userScale = NumVarOrDefault(dfrStr + "gATH_userScale", 0)

	if(!gATH_OverrideNx)
		gATH_Nx = round(normGH) + 1 // one sample per pixel, G and H included
	endif
	if(!gATH_OverrideNy)
		gATH_Ny = gATH_nLayers
	endif

	variable nx = gATH_Nx, ny = gATH_Ny, nz = gATH_nLayers
	variable ux = -(gATH_C2y - gATH_C1y)/normGH, uy = (gATH_C2x - gATH_C1x)/normGH // unit vector across GH
	variable isEven = !mod(width, 2)
	variable nPlanes = width + isEven
	variable i, shift, weight, x1, y1, x2, y2
	variable gx = FarCorner(gATH_C2x - gATH_C1x, nx), gy = FarCorner(gATH_C2y - gATH_C1y, nx) // from G to the far corner
	variable zEnd = (ny == nz) ? nz : FarCorner(nz - 1, ny) // ny == nz: exactly one row per layer, no interpolation

	DFREF saveDF = GetDataFolderDFR()
	SetDataFolder dfr // ImageTransform writes M_ExtractedSurface in the current data folder
	for(i = 0; i < nPlanes; i++)
		shift = i - (nPlanes - 1)/2
		weight = (isEven && (i == 0 || i == nPlanes - 1)) ? 0.5 : 1 // the weights add up to the width
		x1 = gATH_C1x + shift * ux
		y1 = gATH_C1y + shift * uy
		x2 = x1 + gx
		y2 = y1 + gy
		ImageTransform/X={nx, ny, x1, y1, 0, x2, y2, 0, x2, y2, zEnd} extractSurface w3dRef
		WAVE/SDFR=dfr M_ExtractedSurface
		if(width == 1)
			break // nothing to average
		endif
		if(i == 0)
			Duplicate/FREE M_ExtractedSurface, sumFREE, countFREE
			sumFREE = 0
			countFREE = 0
		endif
		MatrixOP/O sumFREE = sumFREE + weight * replaceNaNs(M_ExtractedSurface, 0)
		MatrixOP/O countFREE = countFREE + weight - weight * equal(numType(M_ExtractedSurface), 2) // numType 2 is NaN
	endfor
	if(width > 1)
		M_ExtractedSurface = sumFREE[p][q] / countFREE[p][q] // 0/0 = NaN: no plane has a value here
	endif
	SetDataFolder saveDF

	// ImageTransform does not keep the scales: set both after every extraction
	if(userScale)
		SetScale/I x, 0, normGH * gATH_Xfactor, M_ExtractedSurface
	else
		SetScale/I x, 0, sqrt(((gATH_C2x - gATH_C1x)*gATH_dx)^2 + ((gATH_C2y - gATH_C1y)*gATH_dy)^2), M_ExtractedSurface
	endif
	SetScale/I y, gATH_Ystart, gATH_Yend, M_ExtractedSurface
	SetProfileXRange(dfr)
	return 0
End

/// @function SetProfileXRange
/// @brief Show the profile from G (0) to H, whatever the number of samples.
/// @details
/// Autoscaling an image adds half a column at each end, so the range would change with Nx (for
/// Nx = 2 by half of the length on each side). The outer halves of the first and last columns are
/// cut instead. A range set by the user (zoom) is left alone, autoscale (Ctrl/Cmd-A) to get the
/// full range back at the next update.
/// @param dfr Data folder of the plane profile.
/// @returns Zero after completing the operation, 1 if the profile is not displayed.
static Function SetProfileXRange(DFREF dfr)
	SVAR/SDFR=dfr gATH_WindowNameStr
	WAVE/Z/SDFR=dfr M_ExtractedSurface
	string profileWin = "ATH_ImagePlaneZProf_" + gATH_WindowNameStr
	if(WinType(profileWin) != 1 || !WaveExists(M_ExtractedSurface)) // no window yet in the first call from CreatePanel
		return 1
	endif
	variable xEnd = (DimSize(M_ExtractedSurface, 0) - 1) * DimDelta(M_ExtractedSurface, 0)
	variable lastEnd = str2num(GetUserData(profileWin, "", "ATH_xEnd")) // the range we set last, NaN if none
	variable isAuto = strsearch(AxisInfo(profileWin, "top"), "SetAxis/A", 0) >= 0
	GetAxis/W=$profileWin/Q top
	variable isOurs = abs(V_min) < 1e-4 * lastEnd && abs(V_max - lastEnd) < 1e-4 * lastEnd
	if(!isAuto && !isOurs)
		return 0
	endif
	if(xEnd > 0)
		SetAxis/W=$profileWin top 0, xEnd
		SetWindow $profileWin userdata(ATH_xEnd) = num2str(xEnd, "%.10g")
	else // Nx = 1
		SetAxis/W=$profileWin/A top
	endif
	return 0
End

/// @function FarCorner
/// @brief Extent to give extractSurface so that the last of n samples falls at a given length.
/// @details
/// For an extent D, extractSurface samples at i*D/n, i = 0...n-1, so D itself is never reached
/// (5 layers and Ny = 24: row 20 is already at 20*5/24 = 4.17, past the last layer 4, and is NaN).
/// With D = length*n/(n-1) the last sample is at length.
/// @param length Wanted position of the last sample, relative to the first.
/// @param n Number of samples.
/// @returns The extent D.
static Function FarCorner(variable length, variable n)
	// The factor 1 - 1e-6 keeps rounding from putting the last sample outside the stack (NaN)
	return n > 1 ? length * n/(n - 1) * (1 - 1e-6) : length
End

/// @function DrawProfileBand
/// @brief Draw the line GH and the band that shows the profile width on the source image.
/// @details
/// Replaces everything in the ProgFront layer and leaves UserFront as the active layer.
/// @param dfr Data folder of the plane profile.
/// @param winNameStr Name of the window with the source image.
/// @returns Zero after completing the operation.
static Function DrawProfileBand(DFREF dfr, string winNameStr)
	NVAR/SDFR=dfr gATH_C1x, gATH_C1y, gATH_C2x, gATH_C2y
	variable width = NumVarOrDefault(GetDataFolder(1, dfr) + "gATH_profileWidth", 1)
	variable normGH = sqrt((gATH_C2x - gATH_C1x)^2 + (gATH_C2y - gATH_C1y)^2)

	SetDrawLayer/W=$winNameStr ProgFront
	DrawAction/W=$winNameStr delete
	if(normGH > 0)
		SetDrawEnv/W=$winNameStr linefgc = (65535,0,0,65535), fillpat = 0, linethick = 1, xcoord = top, ycoord = left
		DrawLine/W=$winNameStr gATH_C1x, gATH_C1y, gATH_C2x, gATH_C2y
		// Half of the width on each side of GH, across the line (as in ExtractProfile)
		variable xs = -0.5 * width * (gATH_C2y - gATH_C1y)/normGH
		variable ys =  0.5 * width * (gATH_C2x - gATH_C1x)/normGH
		variable x1 = gATH_C1x + xs, y1 = gATH_C1y + ys
		variable x2 = gATH_C1x - xs, y2 = gATH_C1y - ys
		variable x3 = gATH_C2x - xs, y3 = gATH_C2y - ys
		variable x4 = gATH_C2x + xs, y4 = gATH_C2y + ys
		SetDrawEnv/W=$winNameStr gstart, gname=lineProfileWidth
		SetDrawEnv/W=$winNameStr linefgc = (65535,16385,16385,32767), fillbgc= (65535,16385,16385,32767), fillpat = -1, linethick = 0, xcoord = top, ycoord = left
		DrawPoly/W=$winNameStr x1, y1, 1, 1, {x1, y1, x2, y2, x3, y3, x4, y4}
		SetDrawEnv/W=$winNameStr gstop
	endif
	SetDrawLayer/W=$winNameStr UserFront
	return 0
End

/// @function CursorHookFunction
/// @brief Handle cursor hook events.
/// @details
/// Window hook function. The line profile is drawn from G to H. The extraction, the averaging over
/// the width and the scales are in ExtractProfile.
/// @param s Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function CursorHookFunction(STRUCT WMWinHookStruct &s)
	/// Window hook function
	/// The line profile is drawn from G to H
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(s.winName, "", "ATH_rootdfrStr"))
	NVAR/Z C1x = dfr:gATH_C1x
	NVAR/Z C1y = dfr:gATH_C1y
	NVAR/Z C2x = dfr:gATH_C2x
	NVAR/Z C2y = dfr:gATH_C2y
	NVAR/Z x0 = dfr:gATH_x0
	NVAR/Z dx = dfr:gATH_dx
	NVAR/Z y0 = dfr:gATH_y0
	NVAR/Z dy = dfr:gATH_dy
	NVAR/Z nLayers =  dfr:gATH_nLayers
	NVAR/Z Ystart = dfr:gATH_Ystart
	NVAR/Z Yend = dfr:gATH_Yend
	variable hookResult = 0
	string PlaneProfileWin = GetUserData(s.winName, "", "ATH_LinkedWinImagePPZ")
	switch(s.eventCode)
		case 2: // Kill the window
			RestoreStackScale(dfr)
			// Kill window and folder
			KillWindow/Z $PlaneProfileWin
			KillDataFolder/Z dfr
			hookresult = 1
			break
		case 5:
			DrawProfileBand(dfr, s.winName)
			hookResult = 1
			break
		case 7:
			if(cmpstr(s.cursorName, "G") && cmpstr(s.cursorName, "H")) // It should work only with G, H you might have other cursors on the image
				break
			endif
			if(!strlen(CsrInfo(G, s.winName)) || !strlen(CsrInfo(H, s.winName))) // a cursor was removed
				break
			endif
			// Scale here is p, q
			C1x = hcsr(G, s.winName)
			C1y = vcsr(G, s.winName)
			C2x = hcsr(H, s.winName)
			C2y = vcsr(H, s.winName)
			DrawProfileBand(dfr, s.winName) // here as well as in case 5, to show the band while a cursor moves
			if(ExtractProfile(dfr)) // Cursors G, H cannot overlap
				break
			endif
			ValDisplay GcoordX, value=_NUM:(x0 + C1x*dx),win=$PlaneProfileWin
			ValDisplay GcoordY, value=_NUM:(y0 + C1y*dy),win=$PlaneProfileWin
			ValDisplay HcoordX, value=_NUM:(x0 + C2x*dx),win=$PlaneProfileWin
			ValDisplay HcoordY, value=_NUM:(y0 + C2y*dy),win=$PlaneProfileWin
			variable originalScale = sqrt( ((C2x-C1x)*dx)^2 + ((C2y-C1y)*dy)^2 )
			ValDisplay normGH, value=_NUM:originalScale,win=$PlaneProfileWin
			//hookResult = 1
			break
		case 8: // We have a Window modification event
			if(strlen(PlaneProfileWin)) // if profile plot exists (deleted mouseTrackV < 0 condition)
				NVAR/Z glayer = root:Packages:ATH_DataFolder:W3DImageSlider:$(s.winName):gLayer
				if(!NVAR_Exists(glayer)) // no athina slider on this window: no layer marker
					break
				endif
				//SetDrawLayer/W=$PlaneProfileWin ProgFront
				DrawAction/W=$PlaneProfileWin delete
				SetDrawEnv/W=$PlaneProfileWin xcoord=prel, ycoord=left,linefgc = (65535,0,0) //It should be after the draw action
				// Position from the layers of the stack, not from the rows of the profile: they differ when Ny is overridden
				variable yExtSurfPos = Ystart + glayer * (Yend - Ystart)/max(1, nLayers - 1)
				DrawLine/W=$PlaneProfileWin 0, yExtSurfPos, 1, yExtSurfPos
				TextBox/W=$PlaneProfileWin/F=0/A=LT/C/N=zScaleProfileTag "\\Z12z\Bsc\M\Z12 = " + num2str(yExtSurfPos)
			//	hookresult = 1				
			endif
			break
	endswitch
	return hookResult       // 0 if nothing done, else 1
End

/// @function GraphHookFunction
/// @brief Handle panel hook events.
/// @details
/// ParentGraphWin -- winNameStr. Kill the MyLineProfileHook. We need to reset the link between
/// parentGraphwin (winNameStr) and ATH_LinkedLineProfilePlotStr.
/// @param s Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function GraphHookFunction(STRUCT WMWinHookStruct &s)
	string parentGraphWin = GetUserData(s.winName, "", "ATH_LinkedWinImageSource")
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(s.winName, "", "ATH_rootdfrStr"))
	switch(s.eventCode)
		case 2: // Kill the window
			// parentGraphWin -- winNameStr
			// Kill the MyLineProfileHook
			SetWindow $parentGraphWin, hook(MyImagePlaneProfileZHook) = $""
			// We need to reset the link between parentGraphwin (winNameStr) and ATH_LinkedLineProfilePlotStr
			// see ATH_MainMenuLaunchLineProfile() when we test if with strlen(LinkedPlotStr)
			SetWindow $parentGraphWin userdata(ATH_LinkedWinImagePPZ) = ""
			Cursor/W=$parentGraphWin/K G
			Cursor/W=$parentGraphWin/K H			
			DrawAction/W=$parentGraphWin/L=ProgFront delete
			SetDrawLayer/W=$parentGraphWin UserFront
			if(!RestoreStackScale(dfr)) // the marked lines follow the scaling
				NVAR/SDFR=dfr gATH_x0, gATH_dx, gATH_y0, gATH_dy
				DrawMarkedLines(parentGraphWin, gATH_x0, gATH_dx, gATH_y0, gATH_dy)
			endif
			Execute/P/Q "KillDataFolder/Z " + GetUserData(s.winName, "", "ATH_rootdfrStr")
			break
	endswitch
End

/// @function SaveProfileButton
/// @brief Handle the save profile button action.
/// @details
/// Dispatches the relevant Igor control event and ignores unsupported event codes.
/// @param B_Struct Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function SaveProfileButton(STRUCT WMButtonAction &B_Struct): ButtonControl // Change using UniqueName for displaying

	switch(B_Struct.eventCode)	// numeric switch
		case 2:	// "mouse up after mouse down"
			DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(B_Struct.win, "", "ATH_rootdfrStr"))
			DFREF currdfr = GetDataFolderDFR()
			string targetGraphWin = GetUserData(B_Struct.win, "", "ATH_targetGraphWin")
			SVAR/Z WindowNameStr = dfr:gATH_WindowNameStr, w3dNameStr = dfr:gATH_ImageNameStr, ImagePathname = dfr:gATH_ImagePathname
			Wave/SDFR=dfr M_ExtractedSurface
			NVAR/Z PlotSwitch = dfr:gATH_PlotSwitch, MarkLinesSwitch = dfr:gATH_MarkLinesSwitch
			NVAR/Z C1x = dfr:gATH_C1x, C1y = dfr:gATH_C1y, C2x = dfr:gATH_C2x, C2y = dfr:gATH_C2y
			NVAR/Z Nx = dfr:gATH_Nx, Ny = dfr:gATH_Ny, nLayers = dfr:gATH_nLayers
			NVAR/Z colorcnt = dfr:gATH_colorcnt
			string recreateCmdStr
			DFREF savedfr = GetDataFolderDFR()
			variable red, green, blue
			variable postfix = 0
			string saveImageStr
			string saveWaveBaseNameStr = w3dNameStr + "_PPZ"
			string saveWaveNameStr = CreatedataObjectName(savedfr, saveWaveBaseNameStr, 1, 0, 5)
			Duplicate dfr:M_ExtractedSurface, savedfr:$saveWaveNameStr
			if(PlotSwitch)
				saveImageStr = UniqueName(targetGraphWin + "_s", 6, 0) // unique among windows, not waves
				saveImageStr = ATH_Display#NewImg(savedfr:$saveWaveNameStr, grfName = saveImageStr)
				ModifyGraph/W=$saveImageStr width = 350, height = 470
				SetAxis/A left
				if(Nx > 1) // from G to H, as in the panel (see SetProfileXRange)
					SetAxis/W=$saveImageStr top 0, (DimSize(M_ExtractedSurface, 0) - 1) * DimDelta(M_ExtractedSurface, 0)
				endif
				Execute/P/Q "ModifyGraph/W=$\""+saveImageStr+"\" width=0,height=0"
			endif

			if(MarkLinesSwitch)
				[red, green, blue] = ATH_Graph#GetColor(colorcnt)
				colorcnt += 1
				MarkLine(WindowNameStr, C1x, C1y, C2x, C2y, red, green, blue)
			endif
			// Same corners as in ExtractProfile. The command needs the stack in pixel scaling.
			variable xFar = C1x + FarCorner(C2x - C1x, Nx), yFar = C1y + FarCorner(C2y - C1y, Nx)
			variable zFar = (Ny == nLayers) ? nLayers : FarCorner(nLayers - 1, Ny)
			sprintf recreateCmdStr, "Source: %s\nCmd:ImageTransform/X={%d, %d, %d, %d, 0, %.10g, %.10g, 0, %.10g, "+\
			"%.10g, %.10g} extractSurface %s\n",  ImagePathname, Nx, Ny, C1x, C1y, xFar, yFar, xFar, yFar, zFar, w3dNameStr
			recreateCmdStr += "Cursors(px): G = " + num2str(C1x) + ", " + num2str(C1y) + "; H = " + num2str(C2x) + ", " + num2str(C2y) + "\n"
			// The command gives the plane on GH only. The width is that of the band around GH that was
			// averaged (see ExtractProfile).
			recreateCmdStr += "Width(px): " + num2str(NumVarOrDefault(GetDataFolder(1, dfr) + "gATH_profileWidth", 1)) + "\n"
			Note savedfr:$saveWaveNameStr, recreateCmdStr
			break
	endswitch
	return 0
End

/// @function SetScaleButton
/// @brief Handle the set scale button action.
/// @details
/// The dialog starts with the current values, so a field left as it is keeps its scale. Equal Y
/// values remove the Y scale (layer number). The new scales are applied at once.
/// @param B_Struct Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function SetScaleButton(STRUCT WMButtonAction &B_Struct): ButtonControl

	switch(B_Struct.eventCode)	// numeric switch
		case 2:	// "mouse up after mouse down"
			DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(B_Struct.win, "", "ATH_rootdfrStr"))
			NVAR/Z C1x = dfr:gATH_C1x, C1y = dfr:gATH_C1y, C2x = dfr:gATH_C2x, C2y = dfr:gATH_C2y
			NVAR/Z Xfactor = dfr:gATH_Xfactor, Ystart = dfr:gATH_Ystart, Yend = dfr:gATH_Yend
			NVAR/Z nLayers = dfr:gATH_nLayers
			variable normGH = sqrt((C1x - C2x)^2 + (C1y - C2y)^2)
			if(!(normGH > 0))
				print "Cursors G and H overlap: move one of them before setting the scale."
				return -1
			endif
			variable yTop = max(Ystart, Yend), yBottom = min(Ystart, Yend)
			variable Xscale = -1, Ystart_l = yTop, Yend_l = yBottom // -1: original scale
			if(NumVarOrDefault(GetDataFolder(1, dfr) + "gATH_userScale", 0))
				Xscale = (Xfactor == 1) ? 0 : Xfactor * normGH
			endif
			Prompt Xscale, "X-scale: set cursors and enter the calibrating value \n(0: pixel scale,  > 0: user scale,  < 0 : original scale)"
			Prompt Ystart_l, "Y top value"
			Prompt Yend_l, "Y bottom value (Y_bottom < Y_top)"
			DoPrompt "Set X, Y scale (equal Y values remove the Y scale)", Xscale, Ystart_l, Yend_l
			if(V_flag) // User cancelled
				return -1
			endif
			// Change Y only if a value was edited. A stack with decreasing energy keeps its direction.
			variable isDecreasing = Ystart > Yend
			// The tolerance covers the rounding of the numbers shown in the dialog.
			variable tol = 1e-5 * max(abs(yTop), abs(yBottom))
			if(abs(Ystart_l - yTop) > tol || abs(Yend_l - yBottom) > tol)
				if(Ystart_l == Yend_l)
					Ystart = 0
					Yend = nLayers - 1
				else
					Ystart = isDecreasing ? max(Ystart_l, Yend_l) : min(Ystart_l, Yend_l)
					Yend = isDecreasing ? min(Ystart_l, Yend_l) : max(Ystart_l, Yend_l)
				endif
			endif
			Xfactor = (Xscale > 0) ? Xscale/normGH : 1
			variable/G dfr:gATH_userScale = (Xscale >= 0) // 0: original scale of the stack
			ExtractProfile(dfr)
			break
	endswitch
	return 0
End

/// @function CheckboxPlotProfile
/// @brief Handle the plot-profile checkbox action.
/// @param cb Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function CheckboxPlotProfile(STRUCT WMCheckboxAction& cb) : CheckBoxControl

	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(cb.win, "", "ATH_rootdfrStr"))
	NVAR/Z PlotSwitch = dfr:gATH_PlotSwitch
	switch(cb.checked)
		case 1:		// Mouse up
			PlotSwitch = 1
			break
		case 0:
			PlotSwitch = 0
			break
	endswitch
	return 0
End

/// @function CheckboxMarkLines
/// @brief Handle the mark-lines checkbox action.
/// @param cb Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function CheckboxMarkLines(STRUCT WMCheckboxAction& cb) : CheckBoxControl
	
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(cb.win, "", "ATH_rootdfrStr"))
	NVAR/Z MarkLinesSwitch = dfr:gATH_MarkLinesSwitch
	switch(cb.checked)
		case 1:
			MarkLinesSwitch = 1
			break
		case 0:
			MarkLinesSwitch = 0
			break
	endswitch
	return 0
End

/// @function OverrideNx
/// @brief Toggle manual override of the x sample count.
/// @param cb Igor action structure describing the control or window event.
/// @returns Zero after completing the operation.
static Function OverrideNx(STRUCT WMCheckboxAction& cb) : CheckBoxControl
	
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(cb.win, "", "ATH_rootdfrStr"))
	NVAR/Z OverrideNx = dfr:gATH_OverrideNx
	switch(cb.checked)
		case 1:
			OverrideNx = 1
			break
		case 0:
			OverrideNx = 0
			break
	endswitch
	if(cb.eventCode == 2) // mouse up, not while the window closes
		ExtractProfile(dfr) // unticked: back to the default number of samples
	endif
	return 0
End

/// @function OverrideNy
/// @brief Toggle manual override of the y sample count.
/// @param cb Igor action structure describing the control or window event.
/// @returns Zero after completing the operation.
static Function OverrideNy(STRUCT WMCheckboxAction& cb) : CheckBoxControl
	
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(cb.win, "", "ATH_rootdfrStr"))
	NVAR/Z OverrideNy = dfr:gATH_OverrideNy
	switch(cb.checked)
		case 1:
			OverrideNy = 1
			break
		case 0:
			OverrideNy = 0
			break
	endswitch
	if(cb.eventCode == 2) // mouse up, not while the window closes
		ExtractProfile(dfr) // unticked: back to the default number of samples
	endif
	return 0
End

/// @function SetVariableNx
/// @brief Set the number of x samples of the profile.
/// @details
/// Works only when "Override Nx" is ticked, otherwise the value is put back. ExtractProfile keeps
/// the averaging over the width and sets both axes.
/// @param sv Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function SetVariableNx(STRUCT WMSetVariableAction& sv) : SetVariableControl

	switch(sv.eventCode)
		case 6:
			DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(sv.win, "", "ATH_rootdfrStr"))
			NVAR/Z C1x = dfr:gATH_C1x, C1y = dfr:gATH_C1y, C2x = dfr:gATH_C2x, C2y = dfr:gATH_C2y
			NVAR/Z Nx = dfr:gATH_Nx, OverrideNx = dfr:gATH_OverrideNx
			if(OverrideNx)
				Nx = sv.dval
				ExtractProfile(dfr)
			else
				// No extraction here: this event also comes when ExtractProfile itself updates Nx
				Nx = round(sqrt((C1x - C2x)^2 + (C1y - C2y)^2)) + 1
			endif
			break
	endswitch
	return 0
End

/// @function SetVariableNy
/// @brief Set the number of y samples of the profile.
/// @details
/// Works only when "Override Ny" is ticked, otherwise the value is put back. ExtractProfile keeps
/// the averaging over the width and sets both axes.
/// @param sv Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function SetVariableNy(STRUCT WMSetVariableAction& sv) : SetVariableControl

	switch(sv.eventCode)
		case 6:
			DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(sv.win, "", "ATH_rootdfrStr"))
			NVAR/Z Ny = dfr:gATH_Ny, nLayers = dfr:gATH_nLayers, OverrideNy = dfr:gATH_OverrideNy
			if(OverrideNy)
				Ny = sv.dval
				ExtractProfile(dfr)
			else
				Ny = nLayers
			endif
			break
	endswitch
	return 0
End

/// @function MarkLine
/// @brief Mark the line of a saved profile on the source image.
/// @details
/// The line is kept in pixels in the window's userdata, for DrawMarkedLines.
/// @param winNameStr Name of the window with the source image.
/// @param x0, y0, x1, y1 Ends of the line in pixels.
/// @param red, green, blue Color of the line, 0 to 65535.
/// @returns Zero after completing the operation.
static Function MarkLine(string winNameStr, variable x0, variable y0, variable x1, variable y1, variable red, variable green, variable blue)
	string list = GetUserData(winNameStr, "", "ATH_PPZLines"), item
	sprintf item, "%.10g,%.10g,%.10g,%.10g,%d,%d,%d;", x0, y0, x1, y1, red, green, blue
	DrawLineUserFront(winNameStr, "ATH_PPZLine" + num2istr(ItemsInList(list)), x0, y0, x1, y1, red, green, blue)
	SetWindow $winNameStr, userdata(ATH_PPZLines) = list + item
	return 0
End

/// @function DrawMarkedLines
/// @brief Draw the marked lines again for another scaling of the source image.
/// @details
/// The lines are drawn in axis units. The stack has pixel scaling while the tool is open and its own scaling
/// otherwise, so the lines are converted when the tool opens and closes. A line deleted by hand stays deleted.
/// @param winNameStr Name of the window with the source image.
/// @param offX, stepX, offY, stepY Scaling of the image: offset and step of x and y.
/// @returns Zero after completing the operation.
static Function DrawMarkedLines(string winNameStr, variable offX, variable stepX, variable offY, variable stepY)
	string list = GetUserData(winNameStr, "", "ATH_PPZLines"), groupStr
	variable i, n = ItemsInList(list)
	for(i = 0; i < n; i += 1)
		groupStr = "ATH_PPZLine" + num2istr(i)
		DrawAction/W=$winNameStr/L=UserFront getgroup=$groupStr
		if(!V_flag)
			continue
		endif
		DrawAction/W=$winNameStr/L=UserFront delete=V_startPos, V_endPos
		Make/FREE/D/N=7 lineW = str2num(StringFromList(p, StringFromList(i, list), ","))
		DrawLineUserFront(winNameStr, groupStr, offX + lineW[0]*stepX, offY + lineW[1]*stepY, offX + lineW[2]*stepX, offY + lineW[3]*stepY, lineW[4], lineW[5], lineW[6])
	endfor
	return 0
End

/// @function DrawLineUserFront
/// @brief Draw a dashed line as a named group on the UserFront layer, which stays the active layer.
/// @param winNameStr Name of the window.
/// @param groupStr Name of the group.
/// @param x0, y0, x1, y1 Ends of the line in units of the top and left axes.
/// @param red, green, blue Color of the line, 0 to 65535.
/// @returns Zero after completing the operation.
static Function DrawLineUserFront(string winNameStr, string groupStr, variable x0, variable y0, variable x1, variable y1, variable red, variable green, variable blue)
	SetDrawLayer/W=$winNameStr UserFront
	SetDrawEnv/W=$winNameStr gstart, gname=$groupStr
	SetDrawEnv/W=$winNameStr linefgc = (red, green, blue), fillpat = 0, linethick = 1, dash= 2, xcoord= top, ycoord= left
	DrawLine/W=$winNameStr x0, y0, x1, y1
	SetDrawEnv/W=$winNameStr gstop
	return 0
End

/// @function SetVariableProfileWidth
/// @brief Set the profile width: the width of the band around GH that is averaged.
/// @details
/// The width is in pixels. See ExtractProfile for the averaging.
/// @param sv Igor action structure describing the control or window event.
/// @returns Igor callback status; nonzero indicates that the event was handled.
static Function SetVariableProfileWidth(STRUCT WMSetVariableAction& sv) : SetVariableControl

	switch(sv.eventCode)
		case 6:
			DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(GetUserData(sv.win, "", "ATH_rootdfrStr"))
			NVAR/Z profileWidth = dfr:gATH_profileWidth
			SVAR/Z WindowNameStr = dfr:gATH_WindowNameStr
			profileWidth = max(1, round(sv.dval)) // whole pixels only
			ExtractProfile(dfr)
			DrawProfileBand(dfr, WindowNameStr)
			break
	endswitch
	return 0
End
