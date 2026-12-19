#pragma TextEncoding = "UTF-8"
#pragma rtGlobals=3				// Use modern global access method and strict wave access
#pragma DefaultTab={3,20,4}		// Set default tab width in Igor Pro 9 and later
#pragma IgorVersion = 9
#pragma ModuleName = ATH_ArrowMap

// Arrow map: block-averaged arrows of an angle map, drawn on an image's UserFront layer, as
// pyathina's Magnetism > Arrow Map. Graph > Arrow Map Panel opens a panel beside the graph:
// every change in it redraws the arrows, and closing it keeps them.
//
// The angle map (degrees) is cut into blocks of N x N pixels, and each block gets the circular
// mean of its angles. With the period P (180 for axes such as the XMLD map, 360 for directions)
// an angle θ becomes the unit vector at 360θ/P; the vectors are added, and the mean angle is the
// direction of the sum times P/360. An ordinary mean goes wrong where the angles wrap: as axes,
// 89 and -89 are 2 degrees apart, but their ordinary mean is 0, at right angles to both.
//
// The length of the sum over the number of pixels is the block's uniformity: 1 when all its
// pixels agree, near 0 on a domain wall or in noise. Blocks below the uniformity threshold, or
// with less than half of their pixels finite, get no arrow. Pixels left over at the right and
// bottom, fewer than a block, belong to no block. With a period of 180 arrows have two heads.
//
// Directions are counted counter-clockwise from the right: a value φ is drawn along angle offset + φ,
// or along angle offset - φ with the Anti-clockwise box off. The defaults, 0 and on, suit the angle
// color legend (ATH_AngleLegend) and XMLD maps in the lab frame. By default XM(N)LD map fitting takes the
// camera stack as it is: the map's note says so, the angle offset starts at FoVRot and the box is off. A map
// turned or flipped later says so in its note too, and the offset and the box follow
// (ATH_AngleLegend#WheelDirections). The maps of the former sine fit hold a phase instead; the panel asks
// to fit those again.
//
// The arrows are one group, "ATH_ArrowMap", on the UserFront layer: a new arrow map replaces
// the old one, Remove Arrow Map deletes it, and the drawing tools (Cmd/Ctrl-T) can move it.
// The group holds two polygons whatever the number of arrows, the shafts and the heads, with
// NaN points between the arrows. They are in axis units, so the arrows scale with the image;
// only the line thickness is in points. They are clipped to the plot area and lie under the
// layer's other drawings (color wheel, scale bar). The polygons keep using their waves, in
// root:Packages:ATH_DataFolder:ArrowMap:<graph name>.

Menu "Graph"
	"Arrow Map Panel", /Q, ATH_ArrowMap#MakeArrowMap()
	"Remove Arrow Map", /Q, ATH_ArrowMap#RemoveArrowMap()
End

static StrConstant ksTopImage = "_top image_"
static StrConstant ksPanel = "ArrowMapPanel"
static StrConstant ksPackageDF = "root:Packages:ATH_DataFolder:ArrowMap"
static Constant kMaxArrows = 300000

/// @function MakeArrowMap
/// @brief Open the arrow map panel beside the top graph and draw the arrows with the last settings.
/// @details Every change in the panel redraws the arrows. Closing the panel keeps them.
/// @returns Zero.
static Function MakeArrowMap()
	string win = WinName(0, 1, 1)
	WAVE/Z imgW = ImageNameToWaveRef(win, ATH_AngleLegend#TopImageName(win))
	if(!WaveExists(imgW))
		DoAlert 0, "The top graph needs an image."
		return 0
	endif
	string pnl = win + "#" + ksPanel
	if(WinType(pnl) == 7)
		ControlInfo/W=$pnl ccwC
		if(V_flag) // the panel is already open
			UpdateArrowMap(pnl)
			return 0
		endif
		KillWindow $pnl // a panel of an older version: it has other controls
	endif

	// The last settings
	variable period = Setting("period", 180), block = Setting("block", 16), threshold = Setting("threshold", 0.5)
	variable byUniformity = Setting("byUniformity", 1), scale = Setting("scale", 0.9), thick = Setting("thick", 1.5)
	variable red = Setting("red", 0), green = Setting("green", 0), blue = Setting("blue", 0)
	variable angleOffset = Setting("angleOffset", 0), ccw = Setting("ccw", 1)

	NewPanel/K=1/EXT=0/HOST=$win/N=$ksPanel/W=(0,0,250,325)
	variable yPos = 8, dy = 25
	PopupMenu mapPop, win=$pnl, align=1, pos={240, yPos}, bodyWidth=130, title="Angle map"
	PopupMenu mapPop, win=$pnl, value=#"ATH_ArrowMap#MapList()", mode=1, proc=ATH_ArrowMap#PopProc
	yPos += dy
	PopupMenu periodPop, win=$pnl, align=1, pos={240, yPos}, bodyWidth=130, title="Period"
	PopupMenu periodPop, win=$pnl, value="180°: axes, two heads;360°: directions, one head", mode=(period == 180 ? 1 : 2), proc=ATH_ArrowMap#PopProc
	yPos += dy
	SetVariable blockV, win=$pnl, align=1, pos={240, yPos}, bodyWidth=70, title="Block side (pixels)"
	SetVariable blockV, win=$pnl, limits={1,inf,1}, value=_NUM:block, proc=ATH_ArrowMap#SetVarProc
	yPos += dy
	SetVariable uniV, win=$pnl, align=1, pos={240, yPos}, bodyWidth=70, title="Smallest uniformity"
	SetVariable uniV, win=$pnl, limits={0,1,0.05}, value=_NUM:threshold, proc=ATH_ArrowMap#SetVarProc
	yPos += dy
	PopupMenu lengthPop, win=$pnl, align=1, pos={240, yPos}, bodyWidth=130, title="Length"
	PopupMenu lengthPop, win=$pnl, value="By uniformity;Fixed", mode=(byUniformity ? 1 : 2), proc=ATH_ArrowMap#PopProc
	yPos += dy
	SetVariable scaleV, win=$pnl, align=1, pos={240, yPos}, bodyWidth=70, title="Full length (blocks)"
	SetVariable scaleV, win=$pnl, limits={0.05,5,0.05}, value=_NUM:scale, proc=ATH_ArrowMap#SetVarProc
	yPos += dy
	PopupMenu colorPop, win=$pnl, align=1, pos={240, yPos}, bodyWidth=70, title="Color"
	PopupMenu colorPop, win=$pnl, value=#"\"*COLORPOP*\"", mode=1, popColor=(red, green, blue), proc=ATH_ArrowMap#PopProc
	yPos += dy
	SetVariable thickV, win=$pnl, align=1, pos={240, yPos}, bodyWidth=70, title="Line thickness (points)"
	SetVariable thickV, win=$pnl, limits={0,20,0.25}, value=_NUM:thick, proc=ATH_ArrowMap#SetVarProc
	yPos += dy
	SetVariable offsetV, win=$pnl, align=1, pos={240, yPos}, bodyWidth=70, title="Angle offset (deg)"
	SetVariable offsetV, win=$pnl, limits={-360,360,1}, value=_NUM:angleOffset, proc=ATH_ArrowMap#SetVarProc
	SetVariable offsetV, win=$pnl, help={"Direction of the angle 0. Set by the map's note: FoVRot on a map of a camera stack"}
	yPos += dy
	CheckBox ccwC, win=$pnl, align=1, pos={240, yPos}, side=1, title="Anti-clockwise", value=ccw
	CheckBox ccwC, win=$pnl, help={"Rotation of positive angles"}, proc=ATH_ArrowMap#CheckProc
	yPos += dy
	TitleBox infoT, win=$pnl, pos={12, yPos}, frame=0, title=" "
	Button removeB, win=$pnl, pos={75, 295}, size={100, 22}, title="Remove arrows", proc=ATH_ArrowMap#ButtonProc
	UpdateArrowMap(pnl)
	return 0
End

/// @function MapList
/// @brief Angle maps offered in the panel: the top image, and the 2D waves of its size in the
///        current data folder.
/// @returns Semicolon-separated list.
static Function/S MapList()
	string win = WinName(0, 1, 1), sizeStr
	WAVE/Z imgW = ImageNameToWaveRef(win, ATH_AngleLegend#TopImageName(win))
	if(!WaveExists(imgW))
		return ksTopImage
	endif
	sprintf sizeStr, "DIMS:2,TEXT:0,MINROWS:%d,MAXROWS:%d,MINCOLS:%d,MAXCOLS:%d", DimSize(imgW, 0), DimSize(imgW, 0), DimSize(imgW, 1), DimSize(imgW, 1)
	return ksTopImage + ";" + WaveList("*", ";", sizeStr)
End

/// @function UpdateArrowMap
/// @brief Draw the arrows with the panel's settings, show their number in the panel, and remember
///        the settings for next time.
/// @param pnl Path of the panel, <graph>#ArrowMapPanel.
/// @returns Zero.
static Function UpdateArrowMap(string pnl)
	string win = StringFromList(0, pnl, "#"), mapPath = GetUserData(pnl, "", "map"), info
	WAVE/Z imgW = ImageNameToWaveRef(win, ATH_AngleLegend#TopImageName(win))
	if(strlen(mapPath))
		WAVE/Z angleW = $mapPath
	else
		WAVE/Z angleW = imgW
	endif

	ControlInfo/W=$pnl periodPop
	variable period = (V_Value == 1) ? 180 : 360
	ControlInfo/W=$pnl blockV
	variable block = max(1, round(V_Value))
	ControlInfo/W=$pnl uniV
	variable threshold = V_Value
	ControlInfo/W=$pnl lengthPop
	variable byUniformity = (V_Value == 1)
	ControlInfo/W=$pnl scaleV
	variable scale = max(0.01, V_Value)
	ControlInfo/W=$pnl colorPop
	variable red = V_Red, green = V_Green, blue = V_Blue
	ControlInfo/W=$pnl thickV
	variable thick = max(0, V_Value)
	// The defaults where a panel of an older version lacks the control
	ControlInfo/W=$pnl offsetV
	variable angleOffset = (V_flag == 0 || numtype(V_Value)) ? 0 : V_Value
	ControlInfo/W=$pnl ccwC
	variable ccw = (V_flag == 0) ? 1 : V_Value
	// A map that doesn't lie as in the lab, or was turned or flipped later, needs a rotation, or the other sense:
	// the offset and the box hold them as long as this map is shown
	variable rotation = 0, sense = 1, held = str2num(GetUserData(pnl, "", "mapRotation")), heldSense = str2num(GetUserData(pnl, "", "mapSense"))
	held = numtype(held) ? 0 : held
	heldSense = numtype(heldSense) ? 1 : heldSense
	if(WaveExists(angleW))
		[rotation, sense] = ATH_AngleLegend#WheelDirections(note(angleW))
	endif
	if(rotation != held || sense != heldSense)
		// Back to the lab (u), then onto this map: a lab direction θ lies along rotation + θ, or rotation - θ if mirrored
		variable u = heldSense ? angleOffset - held : held - angleOffset
		angleOffset = sense ? rotation + u : rotation - u
		ccw = (sense == heldSense) ? ccw : !ccw
		SetVariable offsetV, win=$pnl, value=_NUM:angleOffset
		CheckBox ccwC, win=$pnl, value=ccw
		SetWindow $pnl, userdata(mapRotation) = num2str(rotation, "%.17g")
		SetWindow $pnl, userdata(mapSense) = num2str(sense) // one userdata per command
	endif

	variable n = -1
	if(WaveExists(angleW) && WaveDims(angleW) == 2)
		n = DrawArrowMap(win, angleW, period, block, byUniformity, threshold, scale, red, green, blue, thick, angleOffset, ccw)
	endif
	if(n > 0)
		sprintf info, "%d arrows in %d blocks of %d x %d pixels", n, floor(DimSize(angleW, 0)/block) * floor(DimSize(angleW, 1)/block), block, block
		if(GrepString(note(angleW), "FuncFit#XMLD|sin\\(2\\*\\(x \\+ K2")) // its values are not the Néel axis
			info += "\rOld XMLD map: fit the stack again."
		elseif(rotation != 0 && sense && WaveExists(imgW) && !WaveRefsEqual(angleW, imgW) && !GrepString(note(imgW), "(?i)flipped|" + ksATH_FoVRotKey))
			info += "\rThe map is flipped: is the image, too?" // an image of the camera has the same size; a mirrored map lies as it does
		endif
	elseif(n == 0)
		info = "No block reaches this uniformity: take\rsmaller blocks or a lower minimum."
	else
		info = "The angle map must be 2D, of the image's\rsize, with 1 to " + num2istr(kMaxArrows) + " blocks."
	endif
	TitleBox infoT, win=$pnl, title=info

	string settings
	sprintf settings, "period=%g;block=%g;threshold=%g;byUniformity=%g;scale=%g;red=%g;green=%g;blue=%g;thick=%g;", period, block, threshold, byUniformity, scale, red, green, blue, thick
	settings += "angleOffset=" + num2str(sense ? angleOffset - rotation : rotation - angleOffset) + ";ccw=" + num2str(ccw == sense) + ";" // as for a map in the lab
	string/G $PackageVar("settings") = settings
	return 0
End

/// @function PopProc
/// @brief A choice in one of the panel's popup menus: redraw the arrows.
static Function PopProc(STRUCT WMPopupAction &pa) : PopupMenuControl
	if(pa.eventCode != 2) // mouse up
		return 0
	endif
	if(!cmpstr(pa.ctrlName, "mapPop"))
		WAVE/Z mapW = $pa.popStr
		if(cmpstr(pa.popStr, ksTopImage) && WaveExists(mapW)) // keep its path: the current data folder may change
			SetWindow $pa.win, userdata(map) = GetWavesDataFolder(mapW, 2)
		else
			SetWindow $pa.win, userdata(map) = ""
		endif
	endif
	UpdateArrowMap(pa.win)
	return 0
End

/// @function SetVarProc
/// @brief A new value in one of the panel's number fields: redraw the arrows.
static Function SetVarProc(STRUCT WMSetVariableAction &sva) : SetVariableControl
	switch(sva.eventCode)
		case 1: // arrows or scroll wheel
		case 2: // Enter
		case 3: // live update
		case 8: // end of typing
			UpdateArrowMap(sva.win)
			break
	endswitch
	return 0
End

/// @function CheckProc
/// @brief The Anti-clockwise box was clicked: redraw the arrows.
static Function CheckProc(STRUCT WMCheckboxAction &cba) : CheckBoxControl
	if(cba.eventCode == 2) // mouse up
		UpdateArrowMap(cba.win)
	endif
	return 0
End

/// @function ButtonProc
/// @brief Remove arrows: the panel stays, and the next change draws them again.
static Function ButtonProc(STRUCT WMButtonAction &ba) : ButtonControl
	if(ba.eventCode == 2) // mouse up
		RemoveArrowMap(grfName = StringFromList(0, ba.win, "#"))
		TitleBox infoT, win=$ba.win, title="Arrows removed. Any change draws them again."
	endif
	return 0
End

/// @function DrawArrowMap
/// @brief Draw block-averaged arrows of an angle map on a graph's UserFront layer, replacing the
///        arrow map already there.
/// @param win Graph window; the arrows are placed on its top image.
/// @param angleW 2D angle map in degrees, the size of the top image (it may be the top image).
/// @param period 180 for axes (two heads) or 360 for directions (one head).
/// @param block Block side in pixels.
/// @param byUniformity Nonzero: the arrow length follows the block's uniformity. 0: fixed.
/// @param threshold Smallest uniformity (0 to 1) that gets an arrow.
/// @param scale Length of a full arrow as a fraction of the block side.
/// @param red, green, blue Color, 0 to 65535.
/// @param thick Line thickness in points.
/// @param angleOffset Direction of the angle 0, in degrees counter-clockwise from the right.
/// @param ccw Nonzero: positive angles turn counter-clockwise. 0: clockwise.
/// @returns Number of arrows drawn; -1 if the map doesn't have the image's size, is smaller than
///          a block or has more than kMaxArrows blocks, or if the graph has no image axes.
static Function DrawArrowMap(string win, WAVE angleW, variable period, variable block, variable byUniformity,
		variable threshold, variable scale, variable red, variable green, variable blue, variable thick,
		variable angleOffset, variable ccw)

	WAVE/Z imgW = ImageNameToWaveRef(win, ATH_AngleLegend#TopImageName(win))
	if(!WaveExists(imgW) || DimSize(angleW, 0) != DimSize(imgW, 0) || DimSize(angleW, 1) != DimSize(imgW, 1))
		return -1
	endif
	variable nBlocks = floor(DimSize(angleW, 0)/block) * floor(DimSize(angleW, 1)/block)
	if(nBlocks < 1 || nBlocks > kMaxArrows)
		return -1
	endif
	WAVE blockW = BlockMeans(angleW, period, block)
	DoUpdate/W=$win // axis ranges are up to date only after a redraw
	string axisX, axisY
	variable minX, maxX, minY, maxY
	[axisX, minX, maxX, axisY, minY, maxY] = ATH_Graph#GetAxesRange(grfName = win)
	if(!strlen(axisX))
		return -1
	endif

	// The blocks that get an arrow, and the arrow's length as a fraction of a full arrow
	Make/FREE/D/N=(nBlocks) lengthW = (blockW[p][1] >= threshold) ? (byUniformity ? blockW[p][1] : 1) : 0
	Extract/FREE/INDX lengthW, shownW, lengthW > 0
	variable n = numpnts(shownW)
	if(n == 0)
		RemoveArrowMap(grfName = win)
		return 0
	endif

	// Centers, in the image's scaling, and directions. The directions are on the image as athina shows it
	// (column 0 at the left, row 0 at the top), not on the screen: right is along the columns and up
	// against the rows, so the arrows stay on the image however the graph shows it (axes reversed or not,
	// negative scaling), as ATH_AngleLegend#ScreenDirections turns the wheel. Lengths are in axis units.
	variable nBx = floor(DimSize(imgW, 0)/block), stepX = DimDelta(imgW, 0), stepY = DimDelta(imgW, 1)
	variable rightX = sign(stepX), upY = -sign(stepY)
	variable full = scale * block * min(abs(stepX), abs(stepY)) // a full arrow
	variable nHeads = (period == 180) ? 2 : 1
	variable headShare = (period == 180) ? 0.5 : 0.8 // of a short arrow, so that its heads fit
	Make/FREE/D/N=(n) centerX = DimOffset(imgW, 0) + (mod(shownW[p], nBx)*block + (block - 1)/2) * stepX
	Make/FREE/D/N=(n) centerY = DimOffset(imgW, 1) + (floor(shownW[p]/nBx)*block + (block - 1)/2) * stepY
	Make/FREE/D/N=(n) angleRad = (angleOffset + (ccw ? 1 : -1) * blockW[shownW[p]][0]) * pi/180
	Make/FREE/D/N=(n) dirX = cos(angleRad[p]) * rightX
	Make/FREE/D/N=(n) dirY = sin(angleRad[p]) * upY
	Make/FREE/D/N=(n) halfL = 0.5 * full * lengthW[shownW[p]]
	// A head is a third of a full arrow, shorter on short arrows but at least 60 % of that
	Make/FREE/D/N=(n) headL = min(0.32 * full * max(lengthW[shownW[p]], 0.6), headShare * 2 * halfL[p])
	Make/FREE/D/N=(n) tailL = (nHeads == 2) ? halfL[p] - headL[p]/2 : halfL[p] // the shafts end inside the heads

	// Polygons, one column per arrow (shafts) or per head: corners, then a NaN that separates them
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(ksPackageDF + ":" + PossiblyQuoteName(win))
	Make/O/D/N=(3, n) dfr:shaftX/WAVE=shaftX, dfr:shaftY/WAVE=shaftY
	shaftX = (p == 2) ? NaN : centerX[q] + ((p == 1) ? halfL[q] - headL[q]/2 : -tailL[q]) * dirX[q]
	shaftY = (p == 2) ? NaN : centerY[q] + ((p == 1) ? halfL[q] - headL[q]/2 : -tailL[q]) * dirY[q]
	Make/O/D/N=(4, nHeads, n) dfr:headX/WAVE=headX, dfr:headY/WAVE=headY // head 1 points backwards
	headX = (p == 3) ? NaN : centerX[r] + (1 - 2*q) * (halfL[r] - (p > 0)*headL[r]) * dirX[r] - ((p == 1) - (p == 2)) * 0.42 * headL[r] * dirY[r]
	headY = (p == 3) ? NaN : centerY[r] + (1 - 2*q) * (halfL[r] - (p > 0)*headL[r]) * dirY[r] + ((p == 1) - (p == 2)) * 0.42 * headL[r] * dirX[r]
	Redimension/E=1/N=(3*n) shaftX, shaftY
	Redimension/E=1/N=(4*nHeads*n) headX, headY

	SetDrawLayer/W=$win UserFront
	DrawAction/W=$win/L=UserFront getgroup=ATH_ArrowMap
	if(V_flag)
		DrawAction/W=$win/L=UserFront getgroup=ATH_ArrowMap, delete, beginInsert // in the old map's place
	else
		DrawAction/W=$win/L=UserFront beginInsert // at the bottom of the layer: under the color wheel and scale bar
	endif
	SetDrawEnv/W=$win gstart, gname=ATH_ArrowMap
	SetDrawEnv/W=$win push
	// Clip to the plot area. The rectangle is kept in plot coordinates, so it follows zoom and resize
	SetDrawEnv/W=$win xcoord=prel, ycoord=prel, clipRect=(0, 0, 1, 1), save
	SetDrawEnv/W=$win xcoord=$axisX, ycoord=$axisY, dash=0, arrow=0, linefgc=(red, green, blue), fillfgc=(red, green, blue), save
	SetDrawEnv/W=$win linethick=thick, fillpat=0
	DrawPoly/W=$win shaftX[0], shaftY[0], 1, 1, shaftX, shaftY // the first point placed at itself: axis units
	SetDrawEnv/W=$win linethick=0, fillpat=1
	DrawPoly/W=$win headX[0], headY[0], 1, 1, headX, headY
	SetDrawEnv/W=$win pop
	SetDrawEnv/W=$win gstop
	DrawAction/W=$win/L=UserFront endInsert
	return n
End

/// @function RemoveArrowMap
/// @brief Delete the arrow map of a graph.
/// @param grfName (optional) Name of the graph window; the top graph by default.
/// @returns Zero.
static Function RemoveArrowMap([string grfName])
	grfName = SelectString(ParamIsDefault(grfName) ? 0 : 1, WinName(0, 1, 1), grfName)
	if(!strlen(grfName))
		return 0
	endif
	DrawAction/W=$grfName/L=UserFront getgroup=ATH_ArrowMap
	if(V_flag)
		DrawAction/W=$grfName/L=UserFront delete=V_startPos, V_endPos
	endif
	KillDataFolder/Z $(ksPackageDF + ":" + PossiblyQuoteName(grfName)) // the polygons' waves
	return 0
End

/// @function BlockMeans
/// @brief Circular mean (degrees) and uniformity (0 to 1) of every block x block pixels.
/// @param angleW 2D angle map in degrees.
/// @param period Period of the angles, 180 or 360 degrees.
/// @param block Block side in pixels.
/// @returns Free wave with a row per block, block (i, j) in row i + j*(blocks along x): column 0
///          holds the mean angle, column 1 the uniformity; NaN where less than half of a block's
///          pixels are finite. A null wave if the map is smaller than a block.
static Function/WAVE BlockMeans(WAVE angleW, variable period, variable block)
	variable nx = DimSize(angleW, 0), ny = DimSize(angleW, 1)
	variable nBx = floor(nx/block), nBy = floor(ny/block)
	if(nBx < 1 || nBy < 1)
		return $""
	endif
	// Pixel p belongs to block floor(p/block): a block sum of w is binX^t x w x binY
	Make/FREE/D/N=(nx, nBx) binX = (floor(p/block) == q)
	Make/FREE/D/N=(ny, nBy) binY = (floor(p/block) == q)
	Make/FREE/D/N=(nx, ny) okW, cosW, sinW
	MultiThread okW = (numtype(angleW[p][q]) == 0)
	MultiThread cosW = okW[p][q] ? cos(angleW[p][q] * 2*pi/period) : 0
	MultiThread sinW = okW[p][q] ? sin(angleW[p][q] * 2*pi/period) : 0
	MatrixOP/FREE cosSum = binX^t x cosW x binY
	MatrixOP/FREE sinSum = binX^t x sinW x binY
	MatrixOP/FREE nPix = binX^t x okW x binY
	Redimension/E=1/N=(nBx*nBy) cosSum, sinSum, nPix
	Make/FREE/D/N=(nBx*nBy, 2) blockW
	blockW[][0] = (nPix[p] >= 0.5*block^2) ? atan2(sinSum[p], cosSum[p]) * period/(2*pi) : NaN
	blockW[][1] = (nPix[p] >= 0.5*block^2) ? sqrt(cosSum[p]^2 + sinSum[p]^2) / nPix[p] : NaN
	return blockW
End

/// @function Setting
/// @brief A number of the last settings, for the panel.
/// @param key Name of the setting.
/// @param defaultValue Value if there are no last settings.
/// @returns The value.
static Function Setting(string key, variable defaultValue)
	SVAR/Z settings = $PackageVar("settings")
	variable value = SVAR_Exists(settings) ? NumberByKey(key, settings, "=") : NaN
	return numtype(value) ? defaultValue : value
End

/// @function PackageVar
/// @brief Full path of one of this module's globals; creates the package data folder.
/// @param varName Name of the global.
/// @returns Full path of the global.
static Function/S PackageVar(string varName)
	DFREF dfr = ATH_DFR#CreateDataFolderGetDFREF(ksPackageDF)
	return ksPackageDF + ":" + varName
End
