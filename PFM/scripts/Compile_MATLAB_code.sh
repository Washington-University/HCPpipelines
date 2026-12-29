#!/bin/bash
set -eux

scriptdir=$(cd -- "$(dirname -- "$0")" && pwd)

function compile_function()
{
    local funcName="$1"
    shift 1
    local outdir="$scriptdir"/Compiled_"$funcName"
    mkdir -p "$outdir"
    "$MATLAB_HOME"/bin/mcc -m -R -nodisplay -v "$scriptdir/$funcName".m "$@" -d "$outdir"
}

#addpath() adds to the front, while -I adds to the back, so reverse the order

compile_function ApplyWFProfumo \
    -I "$HCPCIFTIRWDIR" \
    -I "$scriptdir" \
    -I "$HCPPIPEDIR/global/matlab" \
    -I "$HCPPIPEDIR/global/matlab/icaDim"

compile_function PostPROFUMO \
    -I "$HCPCIFTIRWDIR" \
    -I "$scriptdir" \
    -I "$HCPPIPEDIR/global/matlab" \
    -I "$HCPPIPEDIR/global/matlab/nets_spectra"

compile_function GroupPFMs \
    -I "$HCPCIFTIRWDIR" \
    -I "$scriptdir" \
    -I "$HCPPIPEDIR/global/matlab"
