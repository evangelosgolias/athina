# athina

## News: pyathina released

There is now a free version of **athina** written in Python, named **pyathina**, that emulates all the operations/functionalities of the original Igor Pro version. In some ways, it even extends the original code. The Python version will be actively developed. Find more info in the following repositories:

https://gitlab.com/evangelosgolias/pyathina

or

https://github.com/evangelosgolias/pyathina

## Introduction

**athina** is a data analysis package for the analysis of image-based data and has special features for analyzing datasets from spectromicroscopy experiments. It can handle data from experimental techniques such as:

-   (X)PEEM / LEEM
-   XMCD / XMLD-PEEM
-   μ-XPS
-   ARPES
-   STM
-   PED
-   and any other image-based dataset

The package includes built-in support for reading multiple file formats,
including: 

- Elmitec's proprietary `.dat` files
- EMMENU `tif` / `tif` stacks
- P3B
- NeXus files

## Citation

If you use athina for your data analysis, please cite it using something like:

"Data analysis was done using the athina package[ref]"

[ref] https://doi.org/10.5281/zenodo.23357840

## System Requirements

-   **Operating Systems:** Windows, macOS
-   **Igor Pro:** Version 9 or later

Igor Pro 9 requires: - Windows 7 or later
- macOS 10.15 (Catalina) or later

For more information about Igor Pro, visit:
https://www.wavemetrics.com

## Installation Guide

You can install **athina** in one of two ways.

### Option 1: Auto-load at startup (recommended)

Copy the `athina` folder from `/src` to:

**Windows**

    C:\Users\UserName\Documents\WaveMetrics\Igor Pro 9 User Files\Igor Procedures

**macOS**

    /Users/UserName/Documents/WaveMetrics/Igor Pro 9 User Files/Igor Procedures


**athina** will automatically load when Igor Pro
starts.

### Option 2: Manually load athina

1.  Copy the `AthinaStartUp.ipf` file to:

**Windows**

    C:\Users\UserName\Documents\WaveMetrics\Igor Pro 9 User Files\Igor Procedures

**macOS**

    /Users/UserName/Documents/WaveMetrics/Igor Pro 9 User Files/Igor Procedures

2.  Copy the `athina` folder from `/src` to:

**Windows**

    C:\Users\UserName\Documents\WaveMetrics\Igor Pro 9 User Files\User Procedures

**macOS**

    /Users/UserName/Documents/WaveMetrics/Igor Pro 9 User Files/User Procedures

Load **athina** from Macros menu as "Macros > Launch athina". 
Once loaded, the software can be unloaded as "Macros > Unload athina". 

## Demo

An Igor Pro `.hdf5` file containing sample data is available in the [following link](https://drive.google.com/file/d/1zWi7-oFuVCTgJjPUVdci8oOXxizhwhBa/view?usp=sharing).

## Documentation

For detailed usage instructions and tutorials on how to use athina, please visit:
https://evangelosgolias.gitlab.io/athina/

#### Note to MAXIV Users
To access the documentation from the intranet of MAXIV synchrotron facility: https://evagko.gitlab-pages.maxiv.lu.se/athina/