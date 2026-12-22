#!/bin/bash
set -eu

pipedirguessed=0
if [[ "${HCPPIPEDIR:-}" == "" ]]
then
    pipedirguessed=1
    export HCPPIPEDIR="$(dirname -- "$0")/../.."
fi

source "$HCPPIPEDIR/global/scripts/newopts.shlib" "$@"
source "$HCPPIPEDIR/global/scripts/debug.shlib" "$@"
source "$HCPPIPEDIR/global/scripts/tempfiles.shlib"
g_matlab_default_mode=1

opts_SetScriptDescription "Aggregate individual subject PFM results and compute group-level time course masks, spectra, maps, and statistics"

#arguments to opts_Add*: switch, variable to set, name for inside of <> in help text, description, [default value if AddOptional], [compatibility flag, ...]
opts_AddMandatory '--study-folder' 'StudyFolder' 'path' "folder that contains all subjects"
opts_AddMandatory '--subject-list' 'SubjlistRaw' '100206@100307...' "list of subject IDs separated by @s"
opts_AddMandatory '--pfm-dimension' 'PFMdim' 'integer' "PFM dimensionality (e.g., 76, 92, 65)"
opts_AddMandatory '--output-string' 'OutputSTRING' 'string' "output string for files"
opts_AddMandatory '--surf-reg-name' 'RegName' 'MSMAll' "the registration string corresponding to the input files"
opts_AddMandatory '--low-res-mesh' 'LowResMesh' 'string' "mesh resolution"
opts_AddMandatory '--runs-timepoints' 'RunsXNumTimePoints' 'integer' "total timepoints across runs (e.g., 4800 for rest, 3880 for task)"
opts_AddMandatory '--pfm-folder' 'PFMFolder' 'path' "path to PFM results folder"
opts_AddOptional '--matlab-run-mode' 'MatlabMode' '0, 1, or 2' "defaults to $g_matlab_default_mode
0 = compiled MATLAB
1 = interpreted MATLAB  
2 = Octave" "$g_matlab_default_mode"

opts_ParseArguments "$@"

if ((pipedirguessed))
then
    log_Err_Abort "HCPPIPEDIR is not set, you must first source your edited copy of Examples/Scripts/SetUpHCPPipeline.sh"
fi

#display the parsed/default values
opts_ShowValues

RegString=""
if [[ "$RegName" != "" ]]
then
    RegString="_$RegName"
fi

case "$MatlabMode" in
    (0)
        if [[ "${MATLAB_COMPILER_RUNTIME:-}" == "" ]]
        then
            log_Err_Abort "to use compiled matlab, you must set and export the variable MATLAB_COMPILER_RUNTIME"
        fi
        ;;
    (1)
        matlab_interpreter=(matlab -nodisplay -nosplash)
        ;;
    (2)
        matlab_interpreter=(octave-cli -q --no-window-system)
        ;;
    (*)
        log_Err_Abort "unrecognized matlab mode '$MatlabMode', use 0, 1, or 2"
        ;;
esac

#shortcut in case the folder gets renamed
this_script_dir=$(dirname "$0")

#matlab function arguments converted to strings
matlab_argarray=("$StudyFolder" "$SubjlistRaw" "$PFMdim" "$OutputSTRING" "$RegString" "$LowResMesh" "$RunsXNumTimePoints" "$PFMFolder")

case "$MatlabMode" in
    (0)
        matlab_cmd=("$this_script_dir/Compiled_GroupPFMs/run_GroupPFMs.sh" "$MATLAB_COMPILER_RUNTIME" "${matlab_argarray[@]}")
        log_Msg "running compiled matlab command: ${matlab_cmd[*]}"
        "${matlab_cmd[@]}"
        ;;
    (1 | 2)
        #reformat argument array so matlab sees them as strings
        matlab_args=""
        for thisarg in "${matlab_argarray[@]}"
        do
            if [[ "$matlab_args" != "" ]]
            then
                matlab_args+=", "
            fi
            matlab_args+="'$thisarg'"
        done
        #matlab exits with status 0 after an error when code is provided on stdin, so catch errors and exit explicitly
        matlabcode="
            try
                addpath('$HCPPIPEDIR/global/matlab');
                addpath('$this_script_dir');
                addpath('$HCPCIFTIRWDIR');
                GroupPFMs($matlab_args);
            catch err
                fprintf(2, '%s\n', err.message);
                for i = 1:numel(err.stack)
                    fprintf(2, '    in %s, line %d\n', err.stack(i).name, err.stack(i).line);
                end
                exit(1);
            end"

        log_Msg "running matlab code: $matlabcode"
        "${matlab_interpreter[@]}" <<<"$matlabcode"
        echo
        ;;
esac
