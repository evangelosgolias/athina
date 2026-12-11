﻿#pragma TextEncoding = "UTF-8"
#pragma rtGlobals=3				// Use modern global access method and strict wave access
#pragma DefaultTab={3,20,4}		// Set default tab width in Igor Pro 9 and later
#pragma IgorVersion = 9
#pragma ModuleName = ATH_AngleLegend
#include <WMImageInfo>

// Angle color legend (color wheel): a cyclic color table folded around a circle, as a key
// for maps of angles (domain or axis directions).
//
// Started from the WaveMetrics routine at
// https://www.wavemetrics.com/forum/general/circular-colorscale
// and rewritten to work as the color wheel of pyathina (pyathina/color_wheel.py).
//
// How the wheel is built
// ----------------------
// Directions are counted counter-clockwise from the right, in degrees. The span from the
// first to the last value is one period: for -90...90 the period is 180 deg, so every color
// appears twice, on opposite sides, as an axis (θ and θ + 180) should; for 0...360 it
// appears once.
//
// Frame "Image": the map's angles are directions on the image. The wheel shows at each
// direction ψ the color of the value ψ.
//
// Frame "Camera": the map holds lab angles and is shown as the camera took it. That image
// is mirrored and turned by FoVRot against the lab, so a value φ lies along the direction
// FoVRot − φ, and the wheel shows at each direction ψ the color of the value FoVRot − ψ.
// Use "Image" for an image that has already been rotated to the lab frame.
//
// Colors
// ------
// "_top image_" takes the color table, its reverse flag and its range from the top image,
// so the wheel shows each value in the color the image gives it. Any table set with the
// color panel (Shift+C) is used this way. The popup also lists Igor's own tables and the
// tables the color panel loads under root:Packages:ATH_DataFolder:ctab; for these the
// first and last values span the whole table.
//
// A new legend replaces the previous one in the same drawing layer, so changing FoVRot
// redraws the wheel turned. To move it by hand, show the drawing tools (Cmd/Ctrl-T) and
// drag the group "AngleColorScale".

Menu "Graph"
	"Make Angle Color Legend", /Q, ATH_AngleLegend#MakeAngleColorLegend()
End
Menu "Panel"
	"Make Angle Color Legend", /Q, ATH_AngleLegend#MakeAngleColorLegend()
End
Menu "Layout"
	"Make Angle Color Legend", /Q, ATH_AngleLegend#MakeAngleColorLegend()
End

static StrConstant ksFromImage = "_top image_"
static StrConstant ksCtabDF = "root:Packages:ATH_DataFolder:ctab:"
static StrConstant ksPackageDF = "root:Packages:ATH_DataFolder:AngleColorLegend"
static Constant kWedges = 360			// one wedge per degree
static Constant kMargin = 14			// points, from the plot area's top-right corner

/// @function MakeAngleColorLegend
/// @brief Ask for the settings and draw an angle color legend in the active window.
/// @returns 1 if the legend was drawn, 0 otherwise.
static Function MakeAngleColorLegend()
	string win = ActiveWin() // if "", we don't have a suitable window topmost
	if(!strlen(win))
		DoAlert 0, "Expected the active window to be a graph, panel, or layout."
		return 0
	endif
	string imgName = TopImageName(win)

	// Last choices
	string tableName = StrVarOrDefault(PackageVar("tableName"), ksFromImage)
	variable first = NumVarOrDefault(PackageVar("first"), -90)
	variable last = NumVarOrDefault(PackageVar("last"), 90)
	variable frame = NumVarOrDefault(PackageVar("frame"), 2) // 1 = image, 2 = camera
	variable fovRot = NumVarOrDefault(PackageVar("fovRot"), 0)
	variable radius = NumVarOrDefault(PackageVar("radius"), 36) // 0.5 inch
	variable x0 = NumVarOrDefault(PackageVar("x0"), NaN)
	variable y0 = NumVarOrDefault(PackageVar("y0"), NaN)
	variable surround = NumVarOrDefault(PackageVar("surround"), 1)
	variable marks = NumVarOrDefault(PackageVar("marks"), 3)

	// The FoVRot of the image's metadata, when it has one, is the value offered
	variable metadataFoV = FoVRotFromImage(win, imgName)
	string fovPrompt = "FoV rotation (deg), camera frame only"
	if(numtype(metadataFoV) == 0)
		fovRot = metadataFoV
		fovPrompt += " [from metadata]"
	endif

	EnsureColorTablesLoaded()
	string tables = ksFromImage + ";" + CTabList()
	DFREF ctabDFR = $ksCtabDF
	if(DataFolderRefStatus(ctabDFR))
		tables += LoadedColorTables(ctabDFR, "")
	endif
	if(WhichListItem(tableName, tables) < 0)
		tableName = ksFromImage
	endif

	Prompt tableName, "Color table", popup, tables
	Prompt first, "First value (deg)"
	Prompt last, "Last value (deg); last - first is one turn of the wheel"
	Prompt frame, "Frame", popup, "Image: angles are directions on the image;Camera: lab ref. frame angles, value φ lies along FoVRot − φ;"
	Prompt fovRot, fovPrompt
	Prompt radius, "Radius (points)"
	Prompt x0, "x of the center (points), NaN for default"
	Prompt y0, "y of the center (points), NaN for default"
	Prompt surround, "Outline thickness (points), 0 for none"
	Prompt marks, "Marks", popup, "None;Ticks;Ticks and labels;Black cross arrows;White cross arrows;"
	DoPrompt "Angle color legend", tableName, first, last, frame, fovRot, radius, x0, y0, surround, marks
	if(V_flag)
		return 0
	endif

	if(numtype(first) || numtype(last) || last - first <= 0 || last - first > 360)
		DoAlert 0, "The last value must be above the first by at most 360 (one turn of the wheel)."
		return 0
	endif
	if(numtype(radius) || radius <= 0)
		DoAlert 0, "The radius must be a positive number."
		return 0
	endif
	if(numtype(fovRot))
		fovRot = 0
	endif

	// Remember the choices for next time
	string/G $PackageVar("tableName") = tableName
	variable/G $PackageVar("first") = first
	variable/G $PackageVar("last") = last
	variable/G $PackageVar("frame") = frame
	variable/G $PackageVar("fovRot") = fovRot
	variable/G $PackageVar("radius") = radius
	variable/G $PackageVar("x0") = x0
	variable/G $PackageVar("y0") = y0
	variable/G $PackageVar("surround") = surround
	variable/G $PackageVar("marks") = marks

	// Colors: the table, whether it is reversed, and the values at its two ends
	string table = tableName
	variable rev = 0, zmin = first, zmax = last
	if(!cmpstr(tableName, ksFromImage))
		if(!strlen(imgName))
			DoAlert 0, "The active window has no image to take the colors from. Choose a color table."
			return 0
		endif
		table = WM_ColorTableForImage(win, imgName)
		if(GetRTError(1) || !strlen(table))
			DoAlert 0, "The top image does not use a color table. Choose a color table."
			return 0
		endif
		rev = WM_ColorTableReversed(win, imgName)
		WM_GetColorTableMinMax(win, imgName, zmin, zmax)
	elseif(WhichListItem(tableName, CTabList()) < 0)
		table = ksCtabDF + tableName // a loaded color table wave
	endif
	WAVE/Z colors = TableColors(table)
	if(!WaveExists(colors))
		DoAlert 0, "Color table " + table + " not found."
		return 0
	endif

	return DrawAngleColorLegend(win, colors, rev, zmin, zmax, first, last, frame == 2, fovRot, x0, y0, radius, surround, marks - 1)
End

/// @function DrawAngleColorLegend
/// @brief Draw the angle color legend in a graph, panel or layout.
/// @param win Target window (or subwindow path).
/// @param colors Color table as an N x 3 (or more columns) wave of red, green, blue.
/// @param rev If nonzero, the table is used reversed.
/// @param zmin Value shown in the table's first color.
/// @param zmax Value shown in the table's last color.
/// @param first First value of the period.
/// @param last Last value of the period; last - first is one turn of the wheel (at most 360).
/// @param camera 0: image frame, a value lies along its own direction. Nonzero: camera frame,
///        a value φ lies along FoVRot − φ.
/// @param fovRot Rotation of the field of view in degrees; used in the camera frame only.
/// @param x0 x of the center in points; NaN for the default position.
/// @param y0 y of the center in points; NaN for the default position.
/// @param radius Radius in points.
/// @param surround Outline thickness in points; 0 for none.
/// @param marks 0 none, 1 ticks, 2 ticks and labels, 3 black cross arrows, 4 white cross arrows.
/// @returns 1 if the legend was drawn, 0 otherwise.
static Function DrawAngleColorLegend(string win, WAVE colors, variable rev, variable zmin, variable zmax,
		variable first, variable last, variable camera, variable fovRot,
		variable x0, variable y0, variable radius, variable surround, variable marks)

	variable period = last - first
	if(numtype(period) || period <= 0 || period > 360 || DimSize(colors, 1) < 3)
		return 0
	endif
	if(!camera)
		fovRot = 0
	endif

	// Default position: the top-right corner of a graph's plot area, else the window center
	variable margin = kMargin + (marks == 2 ? 24 : (marks == 1 ? 8 : 0))
	if(numtype(x0) || numtype(y0))
		if(WinType(win) == 1)
			GetWindow $win psize // plot area in points
			x0 = numtype(x0) ? V_right - radius - margin : x0
			y0 = numtype(y0) ? V_top + radius + margin : y0
		else
			GetWindow $win wsize
			x0 = numtype(x0) ? floor((V_right - V_left)/2) : x0
			y0 = numtype(y0) ? round((V_bottom - V_top)/2) : y0
		endif
	endif

	// A new legend replaces the previous one of this drawing layer
	DrawAction/W=$win getgroup=AngleColorScale
	if(V_flag)
		DrawAction/W=$win delete=V_startPos, V_endPos
	endif

	SetDrawEnv/W=$win push
	SetDrawEnv/W=$win gstart, gname=AngleColorScale
	SetDrawEnv/W=$win xcoord=abs, ycoord=abs, linethick=0, save // absolute coords, no line for wedges

	// Wedges. The drawing's y axis points down, so a direction ψ (counter-clockwise from the
	// right) is at (cos ψ, -sin ψ).
	variable nColors = DimSize(colors, 0)
	variable step = 360/kWedges, overlap = 0.15 // degrees; the overlap hides the seams
	variable red, green, blue
	variable i, a, m, b, idx, value, xa, ya, xm, ym, xb, yb
	for(i = 0; i < kWedges; i += 1)
		a = i*step * pi/180
		m = (i + 0.5)*step * pi/180
		b = ((i + 1)*step + overlap) * pi/180
		value = DirectionValue((i + 0.5)*step, first, last, camera, fovRot)
		idx = ValueColorIndex(value, zmin, zmax, rev, nColors)
		red = colors[idx][0]; green = colors[idx][1]; blue = colors[idx][2]
		SetDrawEnv/W=$win fillfgc=(red, green, blue), fillpat=1, save
		xa = radius*cos(a); ya = -radius*sin(a)
		xm = radius*cos(m); ym = -radius*sin(m)
		xb = radius*cos(b); yb = -radius*sin(b)
		DrawPoly/W=$win/ABS x0, y0, 1, 1, {0, 0, xa, ya, xm, ym, xb, yb, 0, 0}
	endfor

	// Outline
	if(surround > 0)
		SetDrawEnv/W=$win linethick=surround, linefgc=(0,0,0), fillpat=0, save
		DrawOval/W=$win x0 - radius, y0 - radius, x0 + radius, y0 + radius
	endif

	variable direction, k, turn, nTurns
	if(marks == 1 || marks == 2)
		// The first value and the quarters of the turn. A value of a period of 180 or less
		// has two directions, opposite.
		string tickStr
		nTurns = period <= 180 ? 2 : 1
		SetDrawEnv/W=$win linethick=1, linefgc=(0,0,0), fillpat=0, save
		SetDrawEnv/W=$win textrgb=(0,0,0), fsize=9, fstyle=0, textxjust=1, textyjust=1, textrot=0, save
		for(k = 0; k < 4; k += 1)
			value = first + k*period/4
			direction = ValueDirection(value, camera, fovRot)
			for(turn = 0; turn < nTurns; turn += 1)
				a = (direction + 180*turn) * pi/180
				DrawLine/W=$win x0 + (radius + 2)*cos(a), y0 - (radius + 2)*sin(a), x0 + (radius + 8)*cos(a), y0 - (radius + 8)*sin(a)
			endfor
			if(marks == 2)
				if(k == 0 && abs(period - 180) < 1e-9 && abs(first) == abs(last))
					sprintf tickStr, "±%g°", abs(first)
				else
					sprintf tickStr, "%g°", value
				endif
				a = direction * pi/180
				DrawText/W=$win x0 + (radius + 19)*cos(a), y0 - (radius + 19)*sin(a), tickStr
			endif
		endfor
	elseif(marks == 3 || marks == 4)
		// A cross along the directions of the values 0 and 90
		variable arrowRadius = max(3, radius * 0.75)
		if(marks == 3)
			SetDrawEnv/W=$win linefgc=(0,0,0), save
		else
			SetDrawEnv/W=$win linefgc=(65535,65535,65535), save
		endif
		SetDrawEnv/W=$win linethick=1, arrow=3, arrowlen=8, fillpat=0, save // arrows at both ends
		for(k = 0; k < 2; k += 1)
			a = ValueDirection(90*k, camera, fovRot) * pi/180
			DrawLine/W=$win x0 - arrowRadius*cos(a), y0 + arrowRadius*sin(a), x0 + arrowRadius*cos(a), y0 - arrowRadius*sin(a)
		endfor
	endif

	SetDrawEnv/W=$win gstop
	SetDrawEnv/W=$win pop
	return 1
End

/// @function DirectionValue
/// @brief The value shown at a direction of the wheel.
/// @param direction Direction in degrees, counter-clockwise from the right.
/// @param first First value of the period.
/// @param last Last value of the period.
/// @param camera 0: the direction itself. Nonzero: FoVRot − direction.
/// @param fovRot Rotation of the field of view in degrees.
/// @returns The value, folded into first...last.
static Function DirectionValue(variable direction, variable first, variable last, variable camera, variable fovRot)
	if(camera)
		direction = fovRot - direction
	endif
	variable period = last - first
	return first + (direction - first) - period * floor((direction - first)/period)
End

/// @function ValueDirection
/// @brief The direction of a value on the wheel: the inverse of DirectionValue.
/// @param value Value in degrees.
/// @param camera 0: the value itself. Nonzero: FoVRot − value.
/// @param fovRot Rotation of the field of view in degrees.
/// @returns Direction in degrees, counter-clockwise from the right.
static Function ValueDirection(variable value, variable camera, variable fovRot)
	return camera ? fovRot - value : value
End

/// @function ValueColorIndex
/// @brief Row of the color table that shows a value, as an image with range zmin...zmax does.
/// @param value Value to show.
/// @param zmin Value of the table's first color.
/// @param zmax Value of the table's last color.
/// @param rev If nonzero, the table is reversed.
/// @param nColors Number of colors in the table.
/// @returns Row index, 0...nColors-1.
static Function ValueColorIndex(variable value, variable zmin, variable zmax, variable rev, variable nColors)
	variable span = (zmax != zmin) ? zmax - zmin : 1
	variable fraction = limit((value - zmin)/span, 0, 1)
	variable idx = min(floor(fraction * nColors), nColors - 1)
	return rev ? nColors - 1 - idx : idx
End

/// @function TableColors
/// @brief The colors of a color table as a wave.
/// @param table Name of an Igor color table, or full path of a color table wave.
/// @returns N x 3 wave of red, green, blue (0...65535); a null reference if not found.
static Function/WAVE TableColors(string table)
	if(WhichListItem(table, CTabList()) >= 0)
		DFREF saveDF = GetDataFolderDFR()
		SetDataFolder NewFreeDataFolder()
		ColorTab2Wave $table
		WAVE/Z ctab = M_colors
		SetDataFolder saveDF
		return ctab
	endif
	WAVE/Z w = $table
	return w
End

/// @function LoadedColorTables
/// @brief List the color table waves under a data folder, with its subfolders.
/// @param dfr Data folder to list.
/// @param prefix Path of dfr relative to the color table root, ending in ":" ("" for the root).
/// @returns Semicolon-separated paths relative to the color table root.
static Function/S LoadedColorTables(DFREF dfr, string prefix)
	string list = "", name
	variable i, n = CountObjectsDFR(dfr, 1)
	for(i = 0; i < n; i += 1)
		name = GetIndexedObjNameDFR(dfr, 1, i)
		WAVE/Z w = dfr:$name
		if(WaveExists(w) && WaveType(w, 1) == 1 && DimSize(w, 1) >= 3 && DimSize(w, 2) == 0)
			list += prefix + PossiblyQuoteName(name) + ";"
		endif
	endfor
	n = CountObjectsDFR(dfr, 4)
	for(i = 0; i < n; i += 1)
		name = GetIndexedObjNameDFR(dfr, 4, i)
		if(!cmpstr(name, "AngleColorLegend")) // globals of the older legend, not color tables
			continue
		endif
		DFREF sub = dfr:$name
		list += LoadedColorTables(sub, prefix + PossiblyQuoteName(name) + ":")
	endfor
	return list
End

/// @function EnsureColorTablesLoaded
/// @brief Load the color tables of the color panel (Shift+C) if they are not loaded yet.
/// @details Does nothing when athina's ATH_Color module is not available.
/// @returns Zero.
static Function EnsureColorTablesLoaded()
	if(!DataFolderExists(ksCtabDF + "Matplotlib"))
		Execute/Q/Z "ATH_Color#loadColorTableAll()"
	endif
	return 0
End

/// @function FoVRotFromImage
/// @brief The FoV rotation in the metadata of an image, or of the source named in its note.
/// @param win Graph window.
/// @param imgName Image name; "" for none.
/// @returns FOVRot in degrees, NaN if the metadata has none.
static Function FoVRotFromImage(string win, string imgName)
	if(!strlen(imgName))
		return NaN
	endif
	WAVE/Z w = ImageNameToWaveRef(win, imgName)
	if(!WaveExists(w))
		return NaN
	endif
	variable fov = FoVRotFromNote(note(w))
	if(numtype(fov))
		// e.g. an XMLD map: its note names the stack it was fitted from
		string sourceStr
		SplitString/E="Source:[ \\t]*([^\\r\\n]+)" note(w), sourceStr
		WAVE/Z wSrc = $TrimString(sourceStr)
		if(WaveExists(wSrc))
			fov = FoVRotFromNote(note(wSrc))
		endif
	endif
	return fov
End

static Function FoVRotFromNote(string noteStr)
	variable fov = NumberByKey("FOVRot(deg)", noteStr, ":", "\n")
	if(numtype(fov))
		fov = NumberByKey("FOVRot(deg)", noteStr, ":", ";")
	endif
	return fov
End

/// @function PackageVar
/// @brief Full path of one of this package's globals; creates the package data folder.
/// @param varName Name of the global.
/// @returns Full path of the global.
static Function/S PackageVar(string varName)
	if(!DataFolderExists(ksPackageDF))
		NewDataFolder/O root:Packages
		NewDataFolder/O root:Packages:ATH_DataFolder
		NewDataFolder/O $ksPackageDF
	endif
	return ksPackageDF + ":" + PossiblyQuoteName(varName)
End

static Function/S TopImageName(string win)
	if(WinType(win) != 1)
		return ""
	endif
	return StringFromList(0, ImageNameList(win, ";"))
End

static Function/S ActiveWinInWin(string win)
	string active = ""
	if(strlen(win))
		variable type = WinType(win)
		if(type != 0)
			GetWindow $win activeSW // window "path" of the currently active subwindow
			variable activeType = WinType(S_Value)
			if(activeType == 1 || activeType == 3 || activeType == 7) // graph, layout, or panel
				active = S_Value
			endif
		endif
	endif
	return active
End

static Function/S ActiveWin()
	string win = WinName(0, 1+4+64, 1) // topmost graph, layout, or panel
	return ActiveWinInWin(win) // a graph can be a subwindow in a panel or in another graph
End
