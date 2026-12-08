#pragma rtGlobals    = 3
#pragma TextEncoding = "UTF-8"
#pragma IgorVersion  = 9
#pragma DefaultTab	= {3,20,4}			// Set default tab width in Igor Pro 9 and later
#pragma ModuleName  = ATH_Uview
#pragma version = 1.01

// ------------------------------------------------------- //
// Functions to import binary .dat & .dav files created by 
// Elmitec's Uview Software at MAXPEEM beamline of MAX IV.
// 
//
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

/// @module ATH_LoadUview
/// @brief Module ATH_LoadUview.
/// @details
/// This module belongs to the ATH Igor Pro toolkit and contains procedures
/// related to ATH LoadUview functionality.


Structure LONGLONG
	uint32 LONG[2]
EndStructure


Structure UKFileHeader // 104 bytes
	char id[20]  // 0 byte
	int16 size   // 20 bytes
	int16 version // 22 bytes
	int16 BitsPerPixel // 24 bytes
	int16 CameraBitsPerPixel // 26 bytes
	int16 MCPDiameterInPixels // 28 bytes
	uchar hBinning // 30 bytes
	uchar vBinning // 31 bytes
	STRUCT LONGLONG starttime	// 32 bytes // redundant (spare)
	int16 ImageWidth  // 40 bytes
	int16 ImageHeight // 42 bytes
	int16 NrImages // 44 bytes
	int16 attachedRecipeSize // 46 bytes
	char spare[56] // 48 bytes
	// end at 104 bytes
EndStructure

Structure UKImageHeader 
	int16 size // 288 bytes
	int16 version
	int16 ColorScaleLow
	int16 ColorScaleHigh
	STRUCT LONGLONG imagetime
	int16 MaskXshift
	int16 MaskYshift
	uint16 RotateMask
	int16 attachedMarkupSize
	int16 spin
	int16 LEEMdataVersion
	uchar LEEMdata[240]
	uchar applied_processing
	uchar gray_adjust_zone
	uint16 backgroundvalue
	uchar desired_rendering
	uchar desired_rotation_fraction
	int16 rendering_argShort
	float rendering_argFloat
	int16 desired_rotation
	int16 rotation_offset
	int16 spare[2] // to get a size divisible by 8
EndStructure

//Structure UKImageMarkupData
//		uchar MarkupData[128]
//EndStructure

//static constant kpixelsTVIPS = 2048 // Change here if needed. Used for corrupted files only.

/// @function WAVELoadSingleDATFile
/// @brief Load one UView DAT file and return the image wave.
/// @param filepathStr Full path of the input file.
/// @param waveNameStr (optional) Optional destination wave name.
/// @param skipmetadata (optional) If nonzero, skip reading image metadata.
/// @param autoScale (optional) If nonzero, derive physical scaling from the file metadata.
/// @param binX (optional) Horizontal binning factor.
/// @param binY (optional) Vertical binning factor.
/// @param overwrite (optional) If nonzero, replace the source or existing destination.
/// @returns Reference to the result wave; a null wave reference indicates failure where supported.
static Function/WAVE WAVELoadSingleDATFile(string filepathStr, string waveNameStr 
			  [,int skipmetadata, int autoScale,int binX, int binY, int overwrite])
	///< Function to load a single Elmitec binary .dat file.
	/// @param filepathStr string filename (including) pathname. 
	/// If "" a dialog opens to select the file.
	/// @param waveNameStr name of the imported wave. 
	/// If "" the wave name is the filename without the path and extention.
	/// @param skipmetadata int optional and if set to a non-zero value it skips metadata.
	/// @param autoScale int optional scales the imported waves if not 0
	/// @param binX binning for rows
	/// @param binY binning for cols
	/// @return wave reference
	
	skipmetadata = ParamIsDefault(skipmetadata) ? 0: skipmetadata // if set do not read metadata
	autoScale = ParamIsDefault(autoScale) ? 0: autoScale
	binX = ParamIsDefault(binX) ? 1: binX
	binY = ParamIsDefault(binY) ? 1: binY
	overwrite = ParamIsDefault(overwrite) ? 0: overwrite

	variable numRef
	string separatorchar = ":"
	string fileFilters = "dat File (*.dat):.dat;"
	fileFilters += "All Files:.*;"
	string message
	
    if (!strlen(filepathStr) && !strlen(waveNameStr)) 
		message = "Select .dat file. \nFilename will be wave's name. (overwrite)\n "
   		Open/F=fileFilters/M=message/D/R numref
   		filepathStr = S_filename
   		
   		if(!strlen(filepathStr)) // user cancel?
   			return $""
   		endif

   		Open/F=fileFilters/R numRef as filepathStr
		waveNameStr = ParseFilePath(3, filepathStr, separatorchar, 0, 0)
		
	elseif (strlen(filepathStr) && !strlen(waveNameStr))
		message = "Select .dat file. \nWave names are filenames /O.\n "
		Open/F=fileFilters/R numRef as filepathStr
		waveNameStr = ParseFilePath(3, filepathStr, separatorchar, 0, 0)
		
	elseif (strlen(filepathStr) && strlen(waveNameStr))
		message = "Select .dat file. \n Destination wave will be overwritten.\n "
		Open/F=fileFilters/R numRef as filepathStr
		
	elseif (!strlen(filepathStr) && strlen(waveNameStr))
		message = "Select .dat file. \n Destination wave will be overwritten\n "
   		Open/F=fileFilters/M=message/D/R numref
   		filepathStr = S_filename
   		
   		if(!strlen(filepathStr)) // user cancel?
   			return $""
   		endif
   		
		message = "Select .dat file. \nWave names are filenames /O.\n "
		Open/F=fileFilters/R numRef as filepathStr
	else
		Abort "Path for datafile not specified (check ATH_WAVELoadSingleDATFile)!"
	endif
	
	STRUCT UKFileHeader ATHFileHeader
	STRUCT UKImageHeader ATHImageHeader

	FStatus numRef
	// change here if needed

	FSetPos numRef, 0
	FBinRead numRef, ATHFileHeader

	// FileHeader: 104 bytes, or 104 + 128 bytes if version >= 7 and attachedRecipeSize > 0
	// (below version 7, offset 46 is a spare field, FileFormats 2017)
	if(ATHFileHeader.version >= 7 && ATHFileHeader.attachedRecipeSize > 0)
		ATHFileHeader.size += 128
	endif
	
	variable ImageHeaderSize, ImageDataStart, timestamp
			
	FSetPos numRef, ATHFileHeader.size
	FBinRead numRef, ATHImageHeader

	//Elmitec files can have additional markup blocks hence the offsets of 128 bytes
	if(ATHImageHeader.attachedMarkupSize == 0)
		//no markups
		ImageHeaderSize = 288 // UKImageHeader -> 288 bytes
	else
		//Markup blocks multiple of 128 bytes after image header
		ATHImageHeader.attachedMarkupSize = 128 * ((trunc(ATHImageHeader.attachedMarkupSize/128))+1)
		ImageHeaderSize = 288 + ATHImageHeader.attachedMarkupSize 
	endif
	
	variable LEEMdataVersion = ATHImageHeader.LEEMdataVersion <= 2 ? 0: ATHImageHeader.LEEMdataVersion //NB: Added 23.05.2023

	if(ATHFileHeader.version == 9)
		ImageDataStart = 16384
	else
		ImageDataStart = ATHFileHeader.size + ImageHeaderSize + LEEMdataVersion
	endif
	
	//Now read the image [unsigned int 16-bit, /F=2 2 bytes per pixel]
	if(binX == 1 && binY == 1)
		if(overwrite)
			Make/W/U/O/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight) $waveNameStr /WAVE=datWave
		else
			waveNameStr = CreateDataObjectName(GetDataFolderDFR(), waveNameStr, 1,0,1)
			Make/W/U/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight) $waveNameStr /WAVE=datWave
		endif
		FSetPos numRef, ImageDataStart
		FBinRead/F=2/B=3 numRef, datWave
	else
		Make/W/U/O/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight)/FREE datWaveFree
		FSetPos numRef, ImageDataStart
		FBinRead/F=2/B=3 numRef, datWaveFree
		Redimension/S datWaveFree
		if(!overwrite) // make the name unique before the wave is written
			waveNameStr = CreateDataObjectName(GetDataFolderDFR(), waveNameStr, 1,0,1)
		endif
		ImageInterpolate/PXSZ={binX, binY}/DEST=$waveNameStr Pixelate datWaveFree
		WAVE datWave = $waveNameStr
	endif
	
	Close numRef
	
	string mdatastr = ""
	
	if(!skipmetadata)
		timestamp = ATHImageHeader.imagetime.LONG[0]+2^32 * ATHImageHeader.imagetime.LONG[1]
		timestamp *= 1e-7 // t_i converted from 100ns to s
		timestamp -= 9561628800 // t_i converted from Windows Filetime format (01/01/1601) to Mac Epoch format (01/01/1970)
		// If UView can fill the metadata in ATHFileHeader.size then ATHImageHeader.LEEMdataVersion==0, no need to allocate more space. 
		// NB: Added on 23.05.2023.
		variable metadataStart = ATHImageHeader.LEEMdataVersion <= 2 ? (ATHFileHeader.size + 28): (ATHFileHeader.size + ImageHeaderSize) // old files: LEEMdata is 28 bytes into the image header
		mdatastr = filepathStr + "\n"		
		mdatastr += "Timestamp: " + Secs2Date(timestamp, -2) + " " + Secs2Time(timestamp, 3) + "\n"
		if(binX != 1 || binY != 1)
			mdatastr += "Binning: (" + num2str(binX) + ", " + num2str(binY) + ")\n"
		endif			
		mdatastr += StrGetBasicMetadataInfoFromDAT(filepathStr, metadataStart, ImageDataStart, ATHImageHeader.LEEMdataVersion)
		if(autoScale)
			variable imgScaleVar = NumberByKey("FOV(µm)", mdatastr, ":", "\n")
			imgScaleVar = (numtype(imgScaleVar) == 2)? 0: imgScaleVar // NB: Added on 23.05.2023
			SetScale/I x, 0, imgScaleVar, datWave
			SetScale/I y, 0, imgScaleVar, datWave
		endif			
	endif
	
	if(strlen(mdatastr)) // Added to allow ATH_LoadDATFilesFromFolder function to skip Note/K without error
		Note datWave, mdatastr
	endif
	
	return datWave
End

/// @function LoadSingleDATFile
/// @brief Load one UView DAT file into the current data folder.
/// @param filepathStr Full path of the input file.
/// @param waveNameStr (optional) Optional destination wave name.
/// @param skipmetadata (optional) If nonzero, skip reading image metadata.
/// @param autoScale (optional) If nonzero, derive physical scaling from the file metadata.
/// @param binX (optional) Horizontal binning factor.
/// @param binY (optional) Vertical binning factor.
/// @param overwrite (optional) If nonzero, replace the source or existing destination.
/// @returns Zero on success; a nonzero status if the file cannot be loaded.
static Function LoadSingleDATFile(string filepathStr, string waveNameStr
         [,int skipmetadata, int autoScale, int binX, int binY, int overwrite])
	///< Function to load a single Elmitec binary .dat file.
	/// @param filepathStr string pathname. 
	/// If "" a dialog opens to select the file.
	/// @param waveNameStr name of the imported wave. 
	/// If "" the wave name is the filename without the path and extention.
	/// @param skipmetadata is optional and if set to a non-zero value it skips metadata.
	/// @param autoScale int optional scales the imported waves if not 0
	/// @param binX binning for rows
	/// @param binY binning for cols
	
	skipmetadata = ParamIsDefault(skipmetadata) ? 0: skipmetadata // if set do not read metadata
	autoScale = ParamIsDefault(autoScale) ? 0: autoScale
	binX = ParamIsDefault(binX) ? 1: binX
	binY = ParamIsDefault(binY) ? 1: binY
	overwrite = ParamIsDefault(overwrite) ? 0: overwrite
		
	variable numRef
	string separatorchar = ":"
	string fileFilters = "dat File (*.dat):.dat;"
	fileFilters += "All Files:.*;"
	string message
    if (!strlen(filepathStr) && !strlen(waveNameStr)) 
		message = "Select .dat file. \nFilename will be wave's name. (overwrite)\n "
   		Open/F=fileFilters/M=message/D/R numref
   		filepathStr = S_filename
   		
   		if(!strlen(filepathStr)) // user cancel?
   			return NaN
   		endif

   		Open/F=fileFilters/R numRef as filepathStr
		waveNameStr = ParseFilePath(3, filepathStr, separatorchar, 0, 0)
		
	elseif (strlen(filepathStr) && !strlen(waveNameStr))
		message = "Select .dat file. \nWave names are filenames /O.\n "
		Open/F=fileFilters/R numRef as filepathStr
		waveNameStr = ParseFilePath(3, filepathStr, separatorchar, 0, 0)
		
	elseif (!strlen(filepathStr) && strlen(waveNameStr))
		message = "Select .dat file. \n Destination wave will be overwritten\n "
   		Open/F=fileFilters/M=message/D/R numref
   		filepathStr = S_filename
   		
   		if(!strlen(filepathStr)) // user cancel?
   			return NaN
   		endif
   		
		message = "Select .dat file. \nWave names are filenames /O.\n "
		Open/F=fileFilters/R numRef as filepathStr
	else
		Abort "Path for datafile not specified (check ATH_LoadSingleDATFile)!"
	endif
	
	STRUCT UKFileHeader ATHFileHeader
	STRUCT UKImageHeader ATHImageHeader

	FStatus numRef
	// change here if needed

	FSetPos numRef, 0
	FBinRead numRef, ATHFileHeader

	// FileHeader: 104 bytes, or 104 + 128 bytes if version >= 7 and attachedRecipeSize > 0
	// (below version 7, offset 46 is a spare field, FileFormats 2017)
	if(ATHFileHeader.version >= 7 && ATHFileHeader.attachedRecipeSize > 0)
		ATHFileHeader.size += 128
	endif
	
	variable ImageHeaderSize, ImageDataStart, timestamp
			
	FSetPos numRef, ATHFileHeader.size
	FBinRead numRef, ATHImageHeader

	//Elmitec files can have additional markup blocks hence the offsets of 128 bytes
	if(ATHImageHeader.attachedMarkupSize == 0)
		//no markups
		ImageHeaderSize = 288 // UKImageHeader -> 288 bytes
	else
		//Markup blocks multiple of 128 bytes after image header
		ATHImageHeader.attachedMarkupSize = 128 * ((trunc(ATHImageHeader.attachedMarkupSize/128))+1)
		ImageHeaderSize = 288 + ATHImageHeader.attachedMarkupSize 
	endif
	
	variable LEEMdataVersion = ATHImageHeader.LEEMdataVersion <= 2 ? 0: ATHImageHeader.LEEMdataVersion //NB: Added 23.05.2023
	//Now read the image [unsigned int 16-bit, /F=2 2 bytes per pixel]

	if(ATHFileHeader.version == 9)
		ImageDataStart = 16384
	else
		ImageDataStart = ATHFileHeader.size + ImageHeaderSize + LEEMdataVersion
	endif
	
	if(binX == 1 && binY == 1)
		if(overwrite)
			Make/W/U/O/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight) $waveNameStr /WAVE=datWave
		else
			waveNameStr = CreateDataObjectName(GetDataFolderDFR(), waveNameStr, 1,0,1)
			Make/W/U/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight) $waveNameStr /WAVE=datWave
		endif
		FSetPos numRef, ImageDataStart
		FBinRead/F=2/B=3 numRef, datWave
	else
		Make/W/U/O/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight)/FREE datWaveFree
		FSetPos numRef, ImageDataStart
		FBinRead/F=2/B=3 numRef, datWaveFree
		Redimension/S datWaveFree
		if(!overwrite) // make the name unique before the wave is written
			waveNameStr = CreateDataObjectName(GetDataFolderDFR(), waveNameStr, 1,0,1)
		endif
		ImageInterpolate/PXSZ={binX, binY}/DEST=$waveNameStr Pixelate datWaveFree
		WAVE datWave = $waveNameStr
	endif

	Close numRef
		
	string mdatastr = ""
	
	if(!skipmetadata)
		timestamp = ATHImageHeader.imagetime.LONG[0]+2^32 * ATHImageHeader.imagetime.LONG[1]
		timestamp *= 1e-7 // t_i converted from 100ns to s
		timestamp -= 9561628800 // t_i converted from Windows Filetime format (01/01/1601) to Mac Epoch format (01/01/1970)
		// If UView can fill the metadata in ATHFileHeader.size then ATHImageHeader.LEEMdataVersion==0, no need to allocate more space. 
		// NB: Added on 23.05.2023.
		variable metadataStart = ATHImageHeader.LEEMdataVersion <= 2 ? (ATHFileHeader.size + 28): (ATHFileHeader.size + ImageHeaderSize) // old files: LEEMdata is 28 bytes into the image header
		mdatastr = filepathStr + "\n"		
		mdatastr += "Timestamp: " + Secs2Date(timestamp, -2) + " " + Secs2Time(timestamp, 3) + "\n"
		if(binX != 1 || binY != 1)
			mdatastr += "Binning: (" + num2str(binX) + ", " + num2str(binY) + ")\n"
		endif	
		mdatastr += StrGetBasicMetadataInfoFromDAT(filepathStr, metadataStart, ImageDataStart, ATHImageHeader.LEEMdataVersion)
		if(autoScale)
			variable imgScaleVar = NumberByKey("FOV(µm)", mdatastr, ":", "\n")
			imgScaleVar = (numtype(imgScaleVar) == 2)? 0: imgScaleVar // NB: Added on 23.05.2023
			SetScale/I x, 0, imgScaleVar, datWave
			SetScale/I y, 0, imgScaleVar, datWave
		endif	
	endif

	if(strlen(mdatastr)) // Added to allow ATH_LoadDATFilesFromFolder function to skip Note/K without error
		Note datWave, mdatastr
	endif
	
	return 0
End

/// @function StrGetBasicMetadataInfoFromDAT
/// @brief Read basic acquisition metadata from a UView DAT file.
/// @param datafile Full path of the UView DAT file.
/// @param MetadataStartPos Byte offset where metadata begins.
/// @param MetadataEndPos Byte offset where metadata ends.
/// @param LEEMDataVersion UView/LEEM file-format version read from the header.
/// @returns An Igor key-value string containing basic acquisition metadata.
static Function/S StrGetBasicMetadataInfoFromDAT(string datafile, variable MetadataStartPos, 
		   variable MetadataEndPos, variable LEEMDataVersion)
	// Read important metadata from a .dat file. Most metadata are stored in the form
	// tag (units): values, so it's easy to parse using the StringByKey function.
	// The function is used by ATH_ImportImageFromSingleDatFile(string datafile, string FileNameStr)
	// to add the most important metadata as note to the imported image.
	variable numRef
   	Open/R numRef as datafile
   	FSetPos numRef, MetadataStartPos
	// String for all metadata
	string ATHMetaDataStr = ""


	variable buffer
	string strbuffer
	
	do
		FBinRead/U/F=1 numRef, buffer 
		/// We read numbers as unsigned. Following the FileFormats 2017.pdf
		/// from Elmitec, the highest bit of a byte in the metadata section
		/// is used to display or not a specific tag on an image. When you choose not 
		/// to diplay a tag the highest bit is set.
		/// For example in MAXPEEM by default we choose to display the start 
		/// voltage, therefore its value is 0x26 (38 decimal). If the value is recorded
		/// but not shown on the image the value would be 0xA6 (166 decimal)
		
		if (buffer == 0xff)
			FGetPos numRef // the loop test needs the current position
			continue
		endif
		
		buffer = (buffer & 0x80) ? buffer-128 : buffer
		
		// LEEM modules from 0..99 have a fixed format
		// address-name(str)-unit(ASCIII digit)-0-value(float)
		// unit: ";V;mA;A;ºC;K;mV;pA;nA;µA"
		// In ReadBasicMetadataBlock we will get only
		// Start Voltage, Sample Temp. and Objective
		
		// Use StringByKey to extract the metadata

		if (buffer==11 || buffer==38 || buffer==39)
			FReadLine/T=(num2char(0)) numRef, strbuffer			
			if(stringmatch(strbuffer, "*Start Voltage1*")) // or 			
				FBinRead/F=4 numRef, buffer
				ATHMetaDataStr += "STV(V):" + num2str(buffer) + "\n"
			elseif(stringmatch(strbuffer, "*Objective2*")) // or 
				FBinRead/F=4 numRef, buffer
				ATHMetaDataStr += "Objective(mA):" + num2str(buffer) + "\n"
			elseif(stringmatch(strbuffer, "*Sample Temp.*"))
				FBinRead/F=4 numRef, buffer
				ATHMetaDataStr += "SampleTemp(ºC):" + num2str(buffer) + "\n"
			endif
		elseif(buffer >= 0 && buffer <= 99)
			FReadLine/T=(num2char(0)) numRef, strbuffer			
			FBinRead/F=4 numRef, buffer // drop the rest
		elseif(buffer == 100)
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "X(mm):" + num2str(buffer) + "\n"
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "Y(mm):" + num2str(buffer) + "\n"
		elseif(buffer == 101)
			FReadLine /T=(num2char(0)) numRef, strbuffer // old entry, drop
		elseif(buffer == 102)
			FBinRead/F=4 numRef, buffer // old entry, drop
		elseif(buffer == 103)
			FBinRead/F=4 numRef, buffer // old entry, drop
		elseif(buffer == 104)
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "CamExp(s):" + num2str(buffer) + "\n"
			if(LEEMDataVersion > 1)
				// From FileFormats 2017: 2 bytes B1, B2 follow, always.
				// B1 = 0: average off; B1 > 0: average on; B1 < 0 (signed byte, 0xff = -1): sliding average
				FBinRead/U/F=1 numRef, buffer // B1, read unsigned: 128..255 are the negative values
				if(buffer == 0)
					ATHMetaDataStr += "CamMode: No averaging\n"
				elseif(buffer >= 128)
					ATHMetaDataStr += "CamMode: Sliding average\n"
				else
					ATHMetaDataStr += "Average images: " + num2str(buffer) + "\n"
				endif
				FBinRead/U/F=1 numRef, buffer // B2: read and drop in every case
			endif
		elseif(buffer == 105)
			FReadLine/T=(num2char(0)) numRef, strbuffer // drop title
		elseif(buffer == 106) // C1G1 - MCH
			FReadLine/T=(num2char(0)) numRef, strbuffer 
			ATHMetaDataStr += "MCH" // MAXPEEM naming conversion
			FReadLine/T=(num2char(0)) numRef, strbuffer
			ATHMetaDataStr += "(" + RemoveEnding(strbuffer) + "):" // Remove trailing 0x00
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += num2str(buffer) + "\n"
		elseif(buffer == 107) // C1G2 - COL
			FReadLine/T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += "COL" // MAXPEEM naming conversion
			FReadLine/T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += "(" + RemoveEnding(strbuffer) + "):"
			FBinRead/F=4 numRef, buffer
			//ATHMetaDataStr += num2str(buffer) + "\n"
		elseif(buffer == 108) // C2G1 not used at MAXPEEM
			FReadLine/T=(num2char(0)) numRef, strbuffer 
			//ATHMetaDataStr += "MCH" // MAXPEEM naming conversion
			FReadLine/T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += "(" + RemoveEnding(strbuffer) + "):"
			FBinRead/F=4 numRef, buffer
			//ATHMetaDataStr += num2str(buffer) + "\n"
		elseif(buffer == 109) // C2G1 - PCH
			FReadLine /T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += "PCH" // MAXPEEM naming conversion
			FReadLine /T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += "(" + RemoveEnding(strbuffer) + "):"
			FBinRead/F=4 numRef, buffer
			//ATHMetaDataStr += num2str(buffer) + "\n"
		elseif(buffer == 110)
			FReadLine /T=(num2char(0))/ENCG={3,3,1} numRef, strbuffer // TODO: Fix the trailing tab and zeros!
			sscanf strbuffer, "%eµm", buffer
			if(V_flag != 1) // no number (LEED, dispersive plane, "none"): no spatial scaling
				buffer = NaN
			endif
			ATHMetaDataStr += "FOV(µm):" + num2str(buffer) + "\n"
			FBinRead/F=4 numRef, buffer //FOV calculation factor
			ATHMetaDataStr += "FOV calc. fact.:" + num2str(buffer) + "\n"
		elseif(buffer == 111) //drop
			FBinRead/F=4 numRef, buffer // phi
			FBinRead/F=4 numRef, buffer // theta
		elseif(buffer == 112) //drop
			FBinRead/F=4 numRef, buffer // spin
		elseif(buffer == 113)
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "FOVRot(deg):" + num2str(buffer) + "\n"
		elseif(buffer == 114) //drop
			FBinRead/F=4 numRef, buffer // Mirror state
		elseif(buffer == 115) //drop
			FBinRead/F=4 numRef, buffer // MCP screen voltage in kV
		elseif(buffer == 116) //drop
			FBinRead/F=4 numRef, buffer // MCP channelplate voltage in KV
		elseif(buffer >= 120 && buffer <= 130) //drop other gauges if any 
			FReadLine /T=(num2char(0)) numRef, strbuffer // Name
			FReadLine /T=(num2char(0)) numRef, strbuffer // Units
			FBinRead/F=4 numRef, buffer // value
		endif		
		FGetPos numRef
	while (V_filePos < MetadataEndPos)
	Close numRef
	return ATHMetaDataStr // ConvertTextEncoding(ATHMetaDataStr, 1, 1, 3, 2)
End

/// @function StrGetAllMetadataInfoFromDAT
/// @brief Read all supported metadata records from a UView DAT file.
/// @param datafile Full path of the UView DAT file.
/// @param MetadataStartPos Byte offset where metadata begins.
/// @param MetadataEndPos Byte offset where metadata ends.
/// @param LEEMDataVersion UView/LEEM file-format version read from the header.
/// @returns An Igor key-value string containing all recognized metadata records.
static Function/S StrGetAllMetadataInfoFromDAT(string datafile, variable MetadataStartPos, 
           variable MetadataEndPos, variable LEEMDataVersion)
	// Read all metadata from a .dat file. Most metadata are stored in the form
	// tag (units): values, so it's easy to parse using the StringByKey function.
	// The function is used by ATH_ImportImageFromSingleDatFile(string datafile, string FileNameStr)
	// to add the most important metadata as note to the imported image.

	variable numRef
   	Open/R numRef as datafile
   	FSetPos numRef, MetadataStartPos
	// String for all metadata
	string ATHMetaDataStr = ""


	variable buffer 
	string strBuffer, nametag, units
	
	do
		FBinRead/U/F=1 numRef, buffer 
		/// We read numbers as unsigned. Following the FileFormats 2017.pdf
		/// from Elmitec, the highest bit of a byte in the metadata section
		/// is used to display or not a specific tag on an image. When you choose not 
		/// to diplay a tag the highest bit is set.
		/// For example in MAXPEEM by default we choose to display the start 
		/// voltage, therefore its value is 0x26 (38 decimal). If the value is recorded
		/// but not shown on the image the value would be 0xA6 (166 decimal)
		
		if (buffer == 0xff)
			FGetPos numRef // the loop test needs the current position
			continue
		endif
		
		buffer = (buffer & 0x80) ? buffer-128 : buffer

		// LEEM modules from 0..99 have a fixed format
		// address-name(str)-unit(ASCII digit)-0-value(float)
		// unit: ";V;mA;A;ºC;K;mV;pA;nA;µA"
		// In ReadBasicMetadataBlock we will get only
		// Start Voltage, Sample Temp. and Objective
		// Use StringByKey to extract the metadata

		if (buffer >= 0 && buffer <= 99)
			FReadLine/T=(num2char(0)) numRef, strBuffer
			SplitString/E="(.+)(\d)\u0000" strBuffer, nametag, units
			ATHMetaDataStr += nametag
			strswitch(units)
				case "0":
					ATHMetaDataStr += "None" 
					break
				case "1":
					ATHMetaDataStr += "(V)" 
					break
				case "2":
					ATHMetaDataStr += "(mA)" 
					break
				case "3":
					ATHMetaDataStr += "(A)" 
					break
				case "4":
					ATHMetaDataStr += "(ºC)" 
					break
				case "5":
					ATHMetaDataStr += "(K)" 
					break
				case "6":
					ATHMetaDataStr += "(mV)" 
					break
				case "7":
					ATHMetaDataStr += "(pA)" 
					break
				case "8":
					ATHMetaDataStr += "(nA)" 
					break
				case "9":
					ATHMetaDataStr += "(µA)" 
					break
			endswitch
			FBinRead/F=4 numRef, buffer
			if(strlen(nametag)) // there is a zero nametag! Exclude it
				ATHMetaDataStr += ":" + num2str(buffer) + ";"
			endif
		elseif(buffer == 100)
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "X(mm):" + num2str(buffer) + ";"
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "Y(mm):" + num2str(buffer) + ";"
		elseif(buffer == 101)
			FReadLine /T=(num2char(0)) numRef, strbuffer
		elseif(buffer == 102)
			FBinRead/F=4 numRef, buffer
		elseif(buffer == 103)
			FBinRead/F=4 numRef, buffer
		elseif(buffer == 104)
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "CamExp(s):" + num2str(buffer) + "\n"
			if(LEEMDataVersion > 1)
				// From FileFormats 2017: 2 bytes B1, B2 follow, always.
				// B1 = 0: average off; B1 > 0: average on; B1 < 0 (signed byte, 0xff = -1): sliding average
				FBinRead/U/F=1 numRef, buffer // B1, read unsigned: 128..255 are the negative values
				if(buffer == 0)
					ATHMetaDataStr += "CamMode: No averaging\n"
				elseif(buffer >= 128)
					ATHMetaDataStr += "CamMode: Sliding average\n"
				else
					ATHMetaDataStr += "Average images: " + num2str(buffer) + "\n"
				endif
				FBinRead/U/F=1 numRef, buffer // B2: read and drop in every case
			endif	
		elseif(buffer == 105)
			FReadLine/T=(num2char(0)) numRef, strbuffer // drop title
		elseif(buffer == 106) // C1G1
			FReadLine /T=(num2char(0)) numRef, strbuffer 
			ATHMetaDataStr += strbuffer
			FReadLine /T=(num2char(0)) numRef, strbuffer
			ATHMetaDataStr += "(" + strbuffer + "):"
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += num2str(buffer) + ";"
		elseif(buffer == 107) // C1G2
			FReadLine /T=(num2char(0)) numRef, strbuffer
			ATHMetaDataStr += strbuffer
			FReadLine /T=(num2char(0)) numRef, strbuffer
			ATHMetaDataStr += "(" + strbuffer + "):"
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += num2str(buffer) + ";"
		elseif(buffer == 108) // C2G1 not used at MAXPEEM
			FReadLine /T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += strbuffer
			FReadLine /T=(num2char(0)) numRef, strbuffer
			//ATHMetaDataStr += "(" + strbuffer + "):"
			FBinRead/F=4 numRef, buffer
			//ATHMetaDataStr += num2str(buffer) + ";"
		elseif(buffer == 109) // C2G1
			FReadLine /T=(num2char(0)) numRef, strbuffer
			ATHMetaDataStr += strbuffer
			FReadLine /T=(num2char(0)) numRef, strbuffer
			ATHMetaDataStr += "(" + strbuffer + "):"
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += num2str(buffer) + ";"
		elseif(buffer == 110)
			FReadLine /T=(num2char(0))/ENCG={3,3,1} numRef, strbuffer // TODO: Fix the trailing tab and zeros!
			sscanf strbuffer, "%eµm", buffer
			if(V_flag != 1) // no number (LEED, dispersive plane, "none"): no spatial scaling
				buffer = NaN
			endif
			ATHMetaDataStr += "FOV(µm):" + num2str(buffer) + "\n"
			FBinRead/F=4 numRef, buffer //FOV calculation factor
			ATHMetaDataStr += "FOV calc. fact.:" + num2str(buffer) + "\n"
		elseif(buffer == 111) //drop
			FBinRead/F=4 numRef, buffer // phi
			FBinRead/F=4 numRef, buffer // theta
		elseif(buffer == 112) //drop
			FBinRead/F=4 numRef, buffer // spin
		elseif(buffer == 113)
			FBinRead/F=4 numRef, buffer
			ATHMetaDataStr += "FOVRot(deg):" + num2str(buffer) + ";"
		elseif(buffer == 114) //drop
			FBinRead/F=4 numRef, buffer // Mirror state
		elseif(buffer == 115) //drop
			FBinRead/F=4 numRef, buffer // MCP screen voltage in kV
		elseif(buffer == 116) //drop
			FBinRead/F=4 numRef, buffer // MCP channelplate voltage in KV
		elseif(buffer >= 120 && buffer <= 130) //drop other gauges if any 
			FReadLine /T=(num2char(0)) numRef, strbuffer // Name
			FReadLine /T=(num2char(0)) numRef, strbuffer // Units
			FBinRead/F=4 numRef, buffer // value
		endif		
		FGetPos numRef
	while (V_filePos < MetadataEndPos)
	Close numRef
	return ATHMetaDataStr
End

/// @function LoadDATFilesFromFolder
/// @brief Load UView DAT files from a selected folder.
/// @details
/// We use ImageTransform stackImages X to create the 3d wave. Compared to 3d wave assignement it is faster
/// by nearly 3x. Import .dat files that match a pattern from a folder. Waves are named after their filename.
/// Get all the .dat files. Use "????" for all files in IndexedFile third argument.
/// @param folder Source folder path.
/// @param pattern Pattern used to select names or files.
/// @param stack3d (optional) Input 3D image stack.
/// @param wname3d (optional) Wname3d.
/// @param autoscale (optional) Autoscale.
/// @param displayImg (optional) If nonzero, display the result image.
/// @returns NaN if input validation fails; otherwise zero after completing the operation.
static Function LoadDATFilesFromFolder(string folder, string pattern, [int stack3d, string wname3d, int autoscale, int displayImg])
	// We use ImageTransform stackImages X to create the 3d wave. Compared to 3d wave assignement it is faster by nearly 3x.

	/// Import .dat files that match a pattern from a folder. Waves are named after their filename.
	/// @param folder string folder of the .dat files
	/// @param pattern string pattern to filter .dat files, use "*" for all .dat files- empty string gives an error
	/// @param stack3d int optional stack imported .dat files to the 3d wave, kill the imported waves
	/// @param autoScale int optional scales the imported waves if not 0
	/// @param wname3d string optional name of the 3d wave, othewise defaults to ATH_w3d

	stack3d = ParamIsDefault(stack3d) ? 0: stack3d
	wname3d = SelectString(ParamIsDefault(wname3d) ? 0: 1,"", wname3d) // Empty case will be handled below
	autoScale = ParamIsDefault(autoScale) ? 0: autoScale
	stack3d = ParamIsDefault(stack3d) ? 0: stack3d
	displayImg = ParamIsDefault(displayImg) ? 0: displayImg	
	
	string message = "Select a folder."
	string fileFilters = "DAT Files (*.dat):.dat;"
	fileFilters += "All Files:.*;"
	
	NewPath/O/Q/M=message ATH_DATFilesPathTMP
	if (V_flag) // user cancel?
		return NaN
	endif
	PathInfo/S ATH_DATFilesPathTMP
	folder = ParseFilePath(2, S_Path, ":", 0, 0)
	
	DFREF cwDFR = GetDataFolderDFR()
	string basenameStr
	if(!strlen(wname3d))
		basenameStr = ParseFilePath(0, S_Path, ":", 1, 0) // Use it to name the wave if wname3d = "
		wname3d = CreatedataObjectName(cwDFR, basenameStr, 1, 0, 1)
	else
		basenameStr = wname3d
		wname3d = CreatedataObjectName(cwDFR, basenameStr, 1, 0, 1)
	endif
	
	// Get all the .dat files. Use "????" for all files in IndexedFile third argument.
	// Filter the matches with pattern at the second stage.
	string allFiles = ListMatch(SortList(IndexedFile(ATH_DATFilesPathTMP, -1, ".dat"),";", 80), pattern)
		
	variable filesnr = ItemsInList(allFiles)

	// If no files are selected (e.g match pattern return "") warn user
	if (!filesnr)
		Abort "No files match pattern: " + pattern
	endif
	
	string filenameBuffer, datafile2read, filenameStr
	variable i, fovScale
	
	if(stack3d) // Make a folder to import files for the stack
		DFREF saveDF = GetDataFolderDFR()
		SetDataFolder NewFreeDataFolder()
	endif
	// Now get all the files
	for(i = 0; i < filesnr; i += 1)
		filenameBuffer = StringFromList(i, allFiles)
		datafile2read = folder + filenameBuffer
		if(stack3d) // Skip the metadata if you load to a 3dwave
			// Here we assume all the waves have the same x, y scaling 
			if(i == 0) // We get the wave scaling for rows and columnns using the first wave, assumed DimSize(w, 0) == DimSize(w, 1)
					WAVE wname = WAVELoadSingleDATFile(datafile2read, ("ATHWaveToStack_idx_" + num2str(i)), skipmetadata = 0) 
					variable getScaleXY = NumberByKey("FOV(µm)", note(wname), ":", "\n")
					getScaleXY = (numtype(getScaleXY) == 2)? 0: getScaleXY // NB: Added on 23.05.2023
				else
					WAVE wname = WAVELoadSingleDATFile(datafile2read, ("ATHWaveToStack_idx_" + num2str(i)), skipmetadata = 1)
			endif
		else
			filenameStr = ParseFilePath(3, datafile2read, ":", 0, 0)
			WAVE wname = WAVELoadSingleDATFile(datafile2read, filenameStr, skipmetadata = 0)
			fovScale = NumberByKey("FOV(µm)", note(wname), ":", "\n")
			if(autoscale)
				fovScale = (numtype(fovScale) == 2)? 0: fovScale // NB: Added on 23.05.2023
				SetScale/I x, 0, fovScale, $filenameStr
				SetScale/I y, 0, fovScale, $filenameStr 
			endif
		endif		
	endfor

	if(stack3d)
		ImageTransform/NP=(filesnr) stackImages $"ATHWaveToStack_idx_0"
		WAVE M_Stack
		//Add a note to the 3dwave about which files have been loaded
		string note3d
		sprintf note3d, "Timestamp: %s\nFolder: %s\nFiles: %s\n",(date() + " " + time()), folder, allFiles
		Note M_Stack, note3d
		MoveWave M_Stack saveDF:$wname3d
		SetDataFolder saveDF
		KillDataFolder/Z ATH_tmpStorageStackFolder
	else
		KillPath/Z ATH_DATFilesPathTMP
	endif
	if(autoscale && stack3d)
		SetScale/I x, 0, getScaleXY, $wname3d
		SetScale/I y, 0, getScaleXY, $wname3d
	endif
	if(displayImg)
		ATH_Display#NewImg(saveDF:$wname3d)
	endif
	return 0
End

/// @function WAVELoadDATFilesFromFolder
/// @brief Load matching UView DAT files from a folder into an image stack.
/// @param folder Source folder path.
/// @param pattern Pattern used to select names or files.
/// @param wname3dStr (optional) Optional destination name for the assembled image stack.
/// @param autoscale (optional) If nonzero, derive physical scaling from the file metadata.
/// @returns Reference to the result wave; a null wave reference indicates failure where supported.
static Function/WAVE WAVELoadDATFilesFromFolder(string folder, string pattern, [string wname3dStr, int autoscale])
	// We use ImageTransform stackImages X to create the 3d wave. Compared to 3d wave assignement it is faster by nearly 3x.

	/// Import .dat files that match a pattern from a folder. Waves are named after their filename.
	/// @param folder string folder of the .dat files
	/// @param pattern string pattern to filter .dat files, use "*" for all .dat files- empty string gives an error
	/// @param autoScale int optional scales the imported waves if not 0
	/// @param wname3dStr string optional name of the 3d wave, othewise defaults to ATH_w3d

	wname3dStr = SelectString(ParamIsDefault(wname3dStr) ? 0: 1,"", wname3dStr)

	folder = ParseFilePath(2, folder, ":", 0, 0) // We need the last ":"  in path!!!

	NewPath/Q/O ATH_DATFilesPathTMP, folder

	// Get all the .dat files. Use "????" for all files in IndexedFile third argument.
	// Filter the matches with pattern at the second stage.
	string allFiles = ListMatch(SortList(IndexedFile(ATH_DATFilesPathTMP, -1, ".dat"),";", 16), pattern)

	variable filesnr = ItemsInList(allFiles), i

	// If no files are selected (e.g match pattern return "") warn user
	if (!filesnr)
		Abort "No files match pattern: " + pattern
	endif

	string filenameBuffer, datafile2read, filenameStr, basenameStr
	
	if(!strlen(wname3dStr))
		basenameStr = ParseFilePath(0, folder, ":", 1, 0) // Use it to name the wave if wname3d = "
		wname3dStr = CreatedataObjectName(cwDFR, basenameStr, 1, 0, 1)
	else
		basenameStr = wname3dStr
		wname3dStr = CreatedataObjectName(cwDFR, basenameStr, 1, 0, 1)
	endif
		
	DFREF saveDF = GetDataFolderDFR()

	
	if(filesnr == 1)
		filenameBuffer = StringFromList(0, allFiles)
		datafile2read = folder + filenameBuffer
		wname3dStr = CreateDataObjectName(currDF, filenameBuffer, 1, 0, 1)
		WAVE wRef = WAVELoadSingleDATFile(datafile2read, wname3dStr)
		return wRef
	endif
	
	if(filesnr > 1)
		SetDataFolder NewFreeDataFolder()
		filenameBuffer = StringFromList(0, allFiles)
		datafile2read = folder + filenameBuffer
		WAVE wname = WAVELoadSingleDATFile(datafile2read, ("ATHWaveToStack_idx_" + num2str(0)), skipmetadata = 0)
		variable getScaleXY = NumberByKey("FOV(µm)", note(wname), ":", "\n")	
		wname3dStr = CreateDataObjectName(saveDF, wname3dStr, 1, 0, 1)
	endif
	
	// Now get all the files
	for(i = 1; i < filesnr; i += 1)
		filenameBuffer = StringFromList(i, allFiles)
		datafile2read = folder + filenameBuffer
		WAVE wname = WAVELoadSingleDATFile(datafile2read, ("ATHWaveToStack_idx_" + num2str(i)), skipmetadata = 1)
		filenameStr = ParseFilePath(3, datafile2read, ":", 0, 0)
		WAVE wname = WAVELoadSingleDATFile(datafile2read, filenameStr, skipmetadata = 0)
	endfor

	ImageTransform/NP=(filesnr) stackImages $"ATHWaveToStack_idx_0"
	WAVE M_Stack
	//Add a note to the 3dwave about which files have been loaded
	string note3d
	sprintf note3d, "Timestamp: %s\nFolder: %s\nFiles: %s\n",(date() + " " + time()), folder, allFiles
	Note M_Stack, note3d
	MoveWave M_Stack saveDF:$wname3dStr

	// It is assumed that all the imported waves have the same dimensions, use it to scale the 3d wave
	if(autoscale)
		SetScale/I x, 0, getScaleXY, saveDF:$wname3dStr
		SetScale/I y, 0, getScaleXY, saveDF:$wname3dStr
	endif
	KillPath/Z ATH_DATFilesPathTMP
	WAVE wRef = saveDF:$wname3dStr
	SetDataFolder saveDF
	return wRef
End

/// @function LoadMultiplyDATFiles
/// @brief Load multiple UView DAT files selected by the user.
/// @details
/// Load multiply selected .dat files. Note: the selected wave are sort alphanumerically so the first on the
/// list takes the first name in filenames etc.
/// @param skipmetadata (optional) If nonzero, skip reading image metadata.
/// @param autoscale (optional) Autoscale.
/// @param stack3d (optional) Input 3D image stack.
/// @param displayImg (optional) If nonzero, display the result image.
/// @returns NaN if input validation fails; otherwise zero after completing the operation.
static Function LoadMultiplyDATFiles([int skipmetadata, int autoscale, int stack3d, int displayImg])
	/// Load multiply selected .dat files
	/// @param skipmetadata is optional and if set to a non-zero value it skips metadata.
	/// @param autoScale int optional scales the imported waves if not 0
	/// @param stack3d int optional stack imported images
	/// @param displayImg int optional display image only if stacked		
	/// Note: the selected wave are sort alphanumerically so the first on the list takes the 
	/// first name in filenames etc.
	
	skipmetadata = ParamIsDefault(skipmetadata) ? 0: skipmetadata // if set do not read metadata	
	autoScale = ParamIsDefault(autoScale) ? 0: autoScale
	stack3d = ParamIsDefault(stack3d) ? 0: stack3d
	displayImg = ParamIsDefault(displayImg) ? 0: displayImg

	variable numRef, i
    string loadFiles, filepathStr, basenameStr, fileStr0

	string message = "Select .dat files. \n"
	message += "Import overwrites waves with the same name."
	string fileFilters = "DAT File (*.dat):.dat;"
	fileFilters += "All Files:.*;"
   	Open/F=fileFilters/MULT=1/M=message/D/R numref
   	filepathStr = S_filename
	
   	if(!strlen(filepathStr)) // user cancel?
   		return NaN
   	endif	   	
	loadFiles = SortList(S_fileName, "\r", 80) 
	variable nrloadFiles = ItemsInList(loadFiles, "\r")
	if(!nrloadFiles)
		return 1
	endif

	if(stack3d)
		DFREF saveDF = GetDataFolderDFR()
		SetDataFolder NewFreeDataFolder()
		//Get the first wave to have the scale
		fileStr0 = StringFromList(0,loadFiles, "\r")
		WAVE wRef0 = WAVELoadSingleDATFile(fileStr0, "", skipmetadata = skipmetadata, autoscale = autoscale)
		basenameStr = ParseFilePath(0, fileStr0, ":", 1, 1) + "_S" // "_S" for selected files insted of the whole folder
		Rename wRef0, $"ImageToStack_0"
		for(i = 1; i < nrloadFiles; i++)
			WAVE wRef = WAVELoadSingleDATFile(StringFromList(i,loadFiles, "\r"), "", skipmetadata = skipmetadata, autoscale = 0)
			Rename wRef, $("ImageToStack_"+num2str(i))
		endfor
		ImageTransform/NP=(nrloadFiles) stackImages $"ImageToStack_0"
		WAVE M_Stack
		CopyScales wRef0, M_Stack
		string newWaveNameStr = CreateDataObjectName(saveDF, basenameStr, 1, 0, 1)
		Note M_Stack, ("Files loaded to " + newWaveNameStr + ":\n" + loadFiles)
		MoveWave M_Stack, saveDF:$newWaveNameStr
		SetDataFolder saveDF
		if(displayImg)
			ATH_Display#NewImg(saveDF:$newWaveNameStr)
		endif
	else
		for(i = 0; i < nrloadFiles; i++)
			LoadSingleDATFile(StringFromList(i,loadFiles, "\r"), "", skipmetadata = skipmetadata, autoscale = autoscale)
		endfor
	endif
	return 0
End

//// ------ Multithreaded Load --------////

/// @function UviewLoad_Worker
/// @brief Load one UView DAT file in a worker thread.
/// @param filepathStr Full path of the input file.
/// @returns Reference to the result wave; a null wave reference indicates failure where supported.
ThreadSafe static Function/WAVE UviewLoad_Worker(string filepathStr)

	DFREF dfSav= GetDataFolderDFR()

	// Create a free data folder and set it as the current data folder
	SetDataFolder NewFreeDataFolder()
		
	variable numRef, ImageHeaderSize
	Open/R numRef as filepathStr	
	
	STRUCT UKFileHeader ATHFileHeader
	STRUCT UKImageHeader ATHImageHeader
	FSetPos numRef, 0
	FBinRead numRef, ATHFileHeader
	if(ATHFileHeader.version >= 7 && ATHFileHeader.attachedRecipeSize > 0) // 128-byte recipe block
		ATHFileHeader.size += 128
	endif
	if(ATHFileHeader.version == 9) // Updated to handle v9 dat files
		FSetPos numRef, 16384
	else
		FSetPos numRef, ATHFileHeader.size
		FBinRead numRef, ATHImageHeader
		//Elmitec files can have additional markup blocks hence the offsets of 128 bytes
		if(ATHImageHeader.attachedMarkupSize == 0)
			//no markups
			ImageHeaderSize = 288 // UKImageHeader -> 288 bytes
		else
			//Markup blocks multiple of 128 bytes after image header
			ImageHeaderSize = 288 + 128 * ((trunc(ATHImageHeader.attachedMarkupSize/128))+1)
		endif
		variable LEEMdataVersion = ATHImageHeader.LEEMdataVersion <= 2 ? 0: ATHImageHeader.LEEMdataVersion //NB: Added 23.05.2023
		variable ImageDataStart = ATHFileHeader.size + ImageHeaderSize + LEEMdataVersion
		FSetPos numRef, ImageDataStart
	endif
	Make/W/U/O/N=(ATHFileHeader.ImageWidth, ATHFileHeader.ImageHeight) UviewFile		
	FBinRead/F=2/B=3 numRef, UviewFile	
	Close numRef
	SetDataFolder dfSav	
	return UviewFile
End

/// @function LoadDATFilesFromFolderMT
/// @brief Load a folder of UView DAT files using multithreaded conversion.
/// @details
/// Get all the .dat files. Use "????" for all files in IndexedFile third argument.
/// @param displayImg (optional) If nonzero, display the result image.
/// @returns NaN if input validation fails; otherwise zero after completing the operation.
static Function LoadDATFilesFromFolderMT([int displayImg])

	displayImg = ParamIsDefault(displayImg) ? 0: !!displayImg

	variable numRef, i
	string loadFiles, basenameStr, stackNameStr, folder

	NewPath/O/Q/M="Select a folder \n" ATH_DATFilesPathTMP
	if (V_flag) // user cancel?
		return NaN
	endif
	PathInfo/S ATH_DATFilesPathTMP
	folder = ParseFilePath(2, S_Path, ":", 0, 0)
	basenameStr = ParseFilePath(0, S_Path, ":", 1, 0) // Use it to name the wave if wname3d = "
	stackNameStr = CreatedataObjectName(GetDataFolderDFR(), basenameStr, 1, 0, 1)
	// Get all the .dat files. Use "????" for all files in IndexedFile third argument.
	string allFiles = SortList(IndexedFile(ATH_DATFilesPathTMP, -1, ".dat"),";", 80)
	KillPath ATH_DATFilesPathTMP
	variable filesnr = ItemsInList(allFiles)

	// If no files are selected (e.g match pattern return "") warn user
	if (!filesnr)
		print "No .dat files in folder"
		return NaN
	endif
	
	string firstFilename = StringFromList(0, allFiles)

	WAVE/T filesW = ATH_TWave#StringListToTextWave(allFiles,";")
	Make/FREE/WAVE/N=(filesnr) ww	
	MultiThread ww = UviewLoad_Worker(folder+filesW[p])
	if(!SameImageSizesQ(ww, filesW)) // Concatenate would silently make a 1D or 2D wave
		return NaN
	endif
	Concatenate/O {ww}, $stackNameStr
	variable FoV = ReadFovFromDATFile(folder+firstFilename)
	SetScale/I x, 0, FoV, $stackNameStr
	SetScale/I y, 0, FoV, $stackNameStr
	string indices = ATH_String#ExpandRangeStr("0-"+num2str(filesnr-1))	
	Note $stackNameStr, "Loaded from folder: " + folder + "\n"	
	Note $stackNameStr, "---* Imported waves *---\n" + \
	ATH_String#ThreadStr(indices, ATH_TWave#TextWaveToString(filesW), joinstr=">") + \
	"*--------------------------*\n"
	if(displayImg)
		ATH_Display#NewImg($stackNameStr)
	endif
	return 0
End

/// @function LoadMultiplyDATFilesMT
/// @brief Load multiple UView DAT files using multithreaded conversion.
/// @param displayImg (optional) If nonzero, display the result image.
/// @returns NaN if input validation fails; otherwise zero after completing the operation.
static Function LoadMultiplyDATFilesMT([int displayImg])

	displayImg = ParamIsDefault(displayImg) ? 0: !!displayImg

	variable numRef, i
	string loadFiles, basenameStr

	string message = "Select .dat files. \n"
	message += "Import overwrites waves with the same name."
	string fileFilters = "DAT File (*.dat):.dat;"
	fileFilters += "All Files:.*;"
	Open/F=fileFilters/MULT=1/M=message/D/R numref

	if(!strlen(S_fileName)) // user cancel?
		return NaN
	endif
	loadFiles = SortList(S_fileName, "\r", 80)
	variable nrloadFiles = ItemsInList(loadFiles, "\r")
	WAVE/T filesW = ATH_TWave#StringListToTextWave(loadFiles, "\r")
	Make/FREE/WAVE/N=(nrloadFiles) ww	
	MultiThread ww = UviewLoad_Worker(filesW[p])
	if(!SameImageSizesQ(ww, filesW)) // Concatenate would silently make a 1D or 2D wave
		return NaN
	endif
	
	string firstFilename = StringFromList(0,loadFiles,"\r")
	string stackNameStr = CreateDataObjectName(GetDataFolderDFR(),\
	ParseFilePath(0, firstFilename, ":", 1, 1),1,0,1)
	
	Concatenate/O {ww}, $stackNameStr
	variable FoV = ReadFovFromDATFile(firstFilename)
	SetScale/I x, 0, FoV, $stackNameStr
	SetScale/I y, 0, FoV, $stackNameStr
	string indices = ATH_String#ExpandRangeStr("0-"+num2str(nrloadFiles-1))	
	Note $stackNameStr, "---* Imported waves *---\n" + \
	ATH_String#ThreadStr(indices, ATH_TWave#TextWaveToString(filesW), joinstr=">") + \
	"*--------------------------*\n"
	
	if(displayImg)
		ATH_Display#NewImg($stackNameStr)
	endif
	return 0
End

/// @function LoadDATFilesMatchingPattternToStackMT
/// @brief Load matching UView DAT files into a stack using multithreaded conversion.
/// @param displayImg (optional) If nonzero, display the result image.
/// @param pattern (optional) Pattern used to select names or files.
/// @returns NaN if input validation fails; otherwise zero after completing the operation.
static Function LoadDATFilesMatchingPattternToStackMT([int displayImg, int pattern])

	displayImg = ParamIsDefault(displayImg) ? 0: !!displayImg
	pattern = ParamIsDefault(pattern) ? 0: !!pattern	
	variable numRef, i
	string loadFiles, basenameStr, folder, patternStr, filteredFiles, idxStr
	
	NewPath/M="Select a folder to load .dat files (pattern popup follows)"/Q/O ATH_DATFilesPathTMP
	if(V_flag)
		return NaN
	endif
	loadFiles = IndexedFile(ATH_DATFilesPathTMP, -1, ".dat")
	PathInfo/S ATH_DATFilesPathTMP
	folder = ParseFilePath(2, S_Path, ":", 0, 0)
	basenameStr = ParseFilePath(0, S_Path, ":", 1, 0)
	KillPath/Z ATH_DATFilesPathTMP
	
	if(pattern)
		Prompt patternStr, "Pattern can contain \"*\" as wildcard"
		DoPrompt "Enter pattern to match files", patternStr
		if(V_flag) // User cancelled
			return NaN
		endif
		filteredFiles = ListMatch(loadFiles, patternStr)		
	else // ScanGUI measurement ID
		Prompt idxStr, "Load files from ScanID [MAXPEEM, ScanGUI] (e.g. 0042)"
		DoPrompt "Enter ScanID to load matched files", idxStr
		if(V_flag) // User cancelled
			return NaN
		endif
		patternStr = "*-"+idxStr+"-*"
		filteredFiles = ListMatch(loadFiles, patternStr)	
	endif

	loadFiles = SortList(filteredFiles, ";", 80)	
	variable nrloadFiles = ItemsInList(loadFiles)
	if(!nrloadFiles)
		return NaN
	endif
	WAVE/T filesW = ATH_TWave#StringListToTextWave(loadFiles, ";")
	Make/FREE/WAVE/N=(nrloadFiles) ww
	MultiThread ww = UviewLoad_Worker(folder+filesW[p])
	if(!SameImageSizesQ(ww, filesW)) // Concatenate would silently make a 1D or 2D wave
		return NaN
	endif
		
	string stackNameStr = CreateDataObjectName(GetDataFolderDFR(),basenameStr,1,0,1)
	
	Concatenate/O {ww}, $stackNameStr
	variable FoV = ReadFovFromDATFile(folder+StringFromList(0,loadFiles))
	SetScale/I x, 0, FoV, $stackNameStr
	SetScale/I y, 0, FoV, $stackNameStr	
	string indices = ATH_String#ExpandRangeStr("0-"+num2str(nrloadFiles-1))
	string noteStr = "Loaded files matching pattern: " + patternStr	+ "\n" +\
					 "Source: " + folder + "\n"
	Note $stackNameStr, noteStr
	Note $stackNameStr, "---* Imported waves *---\n" + \
	ATH_String#ThreadStr(indices, ATH_TWave#TextWaveToString(filesW), joinstr=">") + \
	"*--------------------------*\n"
	
	if(displayImg)
		ATH_Display#NewImg($stackNameStr)
	endif
	return 0
End

/// @function ReadFovFromDATFile
/// @brief Read the field of view from a UView DAT file header.
/// @details
/// Elmitec files can have additional markup blocks hence the offsets of 128 bytes no markups. Markup blocks
/// multiple of 128 bytes after image header.
/// @param filepathStr Filepath str.
/// @returns The field of view in micrometres, or zero when the metadata value is unavailable.
static Function ReadFovFromDATFile(string filepathStr)
		
	variable numRef, ImageHeaderSize
	Open/R numRef as filepathStr	
	
	STRUCT UKFileHeader ATHFileHeader
	STRUCT UKImageHeader ATHImageHeader
	FSetPos numRef, 0
	FBinRead numRef, ATHFileHeader		
	if(ATHFileHeader.version >= 7 && ATHFileHeader.attachedRecipeSize > 0) // 128-byte recipe block
		ATHFileHeader.size += 128
	endif
	FSetPos numRef, ATHFileHeader.size
	FBinRead numRef, ATHImageHeader
	Close numRef // the metadata reader opens the file itself
	
	//Elmitec files can have additional markup blocks hence the offsets of 128 bytes
	if(ATHImageHeader.attachedMarkupSize == 0)
		//no markups
		ImageHeaderSize = 288 // UKImageHeader -> 288 bytes
	else
		//Markup blocks multiple of 128 bytes after image header
		ImageHeaderSize = 288 + 128 * ((trunc(ATHImageHeader.attachedMarkupSize/128))+1)
	endif
	variable LEEMdataVersion = ATHImageHeader.LEEMdataVersion <= 2 ? 0: ATHImageHeader.LEEMdataVersion //NB: Added 23.05.2023
	variable ImageDataStart = ATHFileHeader.size + ImageHeaderSize + LEEMdataVersion
	variable metadataStart = LEEMdataVersion <= 2 ? (ATHFileHeader.size + 28): (ATHFileHeader.size + ImageHeaderSize) // old files: LEEMdata is 28 bytes into the image header
	string metadataStr = StrGetBasicMetadataInfoFromDAT(filepathStr, metadataStart, ImageDataStart, ATHImageHeader.LEEMdataVersion)
	variable FoV = NumberByKey("FOV(µm)", metadataStr, ":", "\n")
	FoV = (numtype(FoV) == 2)? 0: FoV 
	return FoV
End

/// @function SameImageSizesQ
/// @brief Check that all loaded images have the size of the first one before they are stacked.
/// @details Concatenate silently makes a 1D or 2D wave from images of different sizes.
/// @param ww Wave of wave references to the loaded images.
/// @param filesW Text wave with the file names, in the same order.
/// @returns 1 if all sizes match; otherwise 0, after printing the first file that differs.
static Function SameImageSizesQ(WAVE/WAVE ww, WAVE/T filesW)
	variable i, n = numpnts(ww)
	WAVE w0 = ww[0]
	for(i = 1; i < n; i++)
		WAVE wi = ww[i]
		if(DimSize(wi, 0) != DimSize(w0, 0) || DimSize(wi, 1) != DimSize(w0, 1))
			print "Cannot stack: " + filesW[i] + " is " + num2str(DimSize(wi, 0)) + "x" + num2str(DimSize(wi, 1)) + \
			", " + filesW[0] + " is " + num2str(DimSize(w0, 0)) + "x" + num2str(DimSize(w0, 1)) + "."
			return 0
		endif
	endfor
	return 1
End
