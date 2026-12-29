#!/bin/bash
set -eu

pipedirguessed=0
if [[ "${HCPPIPEDIR:-}" == "" ]]
then
    pipedirguessed=1
    #fix this if the script is more than one level below HCPPIPEDIR
    export HCPPIPEDIR="$(dirname -- "$0")/.."
fi

source "$HCPPIPEDIR/global/scripts/newopts.shlib" "$@"
source "$HCPPIPEDIR/global/scripts/debug.shlib" "$@"
source "$HCPPIPEDIR/global/scripts/tempfiles.shlib" "$@"
source "$HCPPIPEDIR/global/scripts/parallel.shlib" "$@"

g_matlab_default_mode=1

# add steps to this array and in the switch cases below
pipelineSteps=(RunPROFUMO PostPROFUMO RSNRegression GroupPFMs)
defaultStart="${pipelineSteps[0]}"
defaultStopAfter="${pipelineSteps[${#pipelineSteps[@]} - 1]}"
stepsText="$(IFS=$'\n'; echo "${pipelineSteps[*]}")"

#description to use in usage
opts_SetScriptDescription "implements complete PFM pipeline with four main steps: Run PROFUMO, Post-PROFUMO, RSN Regression, and Group PFM processing"

#mandatory parameters
opts_AddMandatory '--study-folder' 'StudyFolder' 'path' "folder that contains all subjects"
opts_AddMandatory '--subject-list' 'SubjlistRaw' '100206@100307...' "list of subject IDs separated by @s"
opts_AddMandatory '--fmri-names' 'fMRINames' 'rfMRI_REST1_LR@rfMRI_REST1_RL...' "list of fmri run names separated by @s"
opts_AddMandatory '--output-fmri-name' 'OutputfMRIName' 'rfMRI_REST' "name to use for PFM pipeline outputs"
opts_AddMandatory '--output-string' 'OutputSTRING' 'string' "output string for individual subject files (typically includes dimension, group name, and seed)"
opts_AddMandatory '--proc-string' 'fMRIProcSTRING' 'string' "file name component representing the preprocessing already done, e.g. 'hp0_clean_tclean' ('_Atlas', the registration string, and an underscore are prepended automatically)"
opts_AddMandatory '--group-average-name' 'GroupAverageName' 'string' 'name to use for the group output folder'
opts_AddMandatory '--pfm-dimension' 'PFMdim' 'integer' "PFM dimensionality (e.g., 76, 92, 65)"
opts_AddMandatory '--pfm-folder' 'PFMFolder' 'path' "path to PFM results folder containing Results.ppp"
opts_AddMandatory '--surf-reg-name' 'RegName' 'MSMAll' "the registration string corresponding to the input files"
opts_AddMandatory '--profumo-config' 'ProfumoConfig' 'path' "path to PROFUMO JSON configuration file, which must use the names from --subject-list and --fmri-names. Runs that exist but aren't in this file are excluded from all steps"
opts_AddMandatory '--profumo-tr' 'TR' "seconds" "repetition time for PROFUMO analysis"
opts_AddMandatory '--ref-image' 'RefImage' 'path' "reference image for PROFUMO postprocessing"
opts_AddMandatory '--runs-timepoints' 'RunsXNumTimePoints' "total timepoints across runs" "total timepoints across runs"
opts_AddMandatory '--concat-name' 'ConcatName' "concatenated fMRI name if using multi-run data" ''
opts_AddMandatory '--volume-template-file' 'VolumeTemplateFile' "volume template file path" ''

#PROFUMO specific parameters
opts_AddOptional '--profumo-threads' 'ProfumoThreads' 'integer' "number of threads for PROFUMO" '-1'
opts_AddOptional '--profumo-dof-correction' 'DOFCorrection' 'float' "DOF correction for PROFUMO" '0.5'
opts_AddOptional '--profumo-cov-model' 'CovModel' 'string' "covariance model for PROFUMO" 'Subject'
opts_AddOptional '--profumo-singularity' 'ProfumoSingularity' 'path' "path to PROFUMO singularity container"
opts_AddOptional '--profumo-random-seed' 'RandomSeed' 'integer' "random seed for PROFUMO" '123'
opts_AddOptional '--profumo-multi-start-iterations' 'MultiStartIterations' 'integer' "number of iterations of group-level spatial decomposition before inferring full model" '5'
opts_AddOptional '--profumo-initial-maps' 'InitialMaps' 'path' "file to initialise the decomposition based on spatial maps"
opts_AddOptional '--profumo-load-sequentially' 'LoadSequentially' 'YES or NO' "load data sequentially in PROFUMO (useful for memory management)" 'YES'
opts_AddOptional '--num-wishart' 'NumWishart' 'integer' "number of Wishart filter iterations for prefiltering (0 to skip)" '0'

# PROFUMO input preparation parameters (scaling is applied after Wishart filtering, if any, and undone in the subject maps by PostPROFUMO)
opts_AddOptional '--keep-wishart-files' 'KeepWishartFiles' 'YES or NO' "keep Wishart-filtered and/or scaled input files after PROFUMO instead of deleting (default NO)" 'NO'
opts_AddOptional '--variance-normalization' 'VarNorm' 'YES or NO' "Variance normalize data before PROFUMO, with or without Wishart filtering (default YES)" 'YES'
opts_AddOptional '--weight-vertex-areas' 'VAweight' 'YES or NO' "Weight data by vertex areas before PROFUMO, with or without Wishart filtering (default YES)" 'YES'

#optional parameters
opts_AddOptional '--low-res-mesh' 'LowResMesh' 'string' "mesh resolution, like '32' for 32k_fs_LR" '32'

#RSN regression specific parameters
opts_AddOptional '--fix-legacy-bias' 'FixLegacyBias' 'YES or NO' 'whether the input data used legacy bias correction' 'NO'
opts_AddOptional '--scale-factor' 'ScaleFactor' 'float' 'scale factor for RSN regression' '0.01'


#general settings
opts_AddOptional '--starting-step' 'startStep' 'step' "what step to start processing at, one of:
$stepsText" "$defaultStart"
opts_AddOptional '--stop-after-step' 'stopAfterStep' 'step' "what step to stop processing after, same valid values as --starting-step" "$defaultStopAfter"
opts_AddOptional '--parallel-limit' 'parLimit' 'integer' "set how many subjects to do in parallel during RSN regression, defaults to all detected physical cores" '-1'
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

if [[ "$ProfumoThreads" == "-1" ]]; then
    ProfumoThreads=$(par_numphys)
fi  

#processing code goes here
IFS='@' read -a Subjlist <<<"$SubjlistRaw"
IFS='@' read -a fMRINamesArray <<<"$fMRINames"

FixLegacyBiasBool=$(opts_StringToBool "$FixLegacyBias")
KeepWishartBool=$(opts_StringToBool "$KeepWishartFiles")
VarNormBool=$(opts_StringToBool "$VarNorm")
VAweightBool=$(opts_StringToBool "$VAweight")
LoadSequentiallyBool=$(opts_StringToBool "$LoadSequentially")

if ! [[ "$parLimit" == "-1" || "$parLimit" =~ [1-9][0-9]* ]]
then
    log_Err_Abort "--parallel-limit must be a positive integer or -1, provided value: '$parLimit'"
fi

function stepNameToInd()
{
    for ((i = 0; i < ${#pipelineSteps[@]}; ++i))
    do
        if [[ "$1" == "${pipelineSteps[i]}" ]]
        then
            echo "$i"
            return
        fi
    done
    log_Err_Abort "unrecognized step name: '$1'"
}



startInd=$(stepNameToInd "$startStep")
stopAfterInd=$(stepNameToInd "$stopAfterStep")

if ((startInd > stopAfterInd))
then
    log_Err_Abort "starting step '$startStep' must not be after the stopping step '$stopAfterStep'"
fi

RegString=""
if [[ "$RegName" != "" ]]
then
    RegString="_$RegName"
fi
T1wFolder="T1w" # location of individuals' ACPC-aligned physical-space images
AtlasSpaceFolder="MNINonLinear" # location of template-space images

#wishart filtering, variance normalization, and vertex area weighting all require making modified copies of the input data
prepareInputs=0
if ((NumWishart > 0 || VarNormBool || VAweightBool))
then
    prepareInputs=1
fi

function stepWillRun()
{
    local ind
    ind=$(stepNameToInd "$1")
    ((ind >= startInd && ind <= stopAfterInd))
}

#check inputs before doing anything slow, or removing any previous outputs
if [[ ! -f "$ProfumoConfig" ]]
then
    log_Err_Abort "PROFUMO config file not found: '$ProfumoConfig'"
fi
if stepWillRun RunPROFUMO || stepWillRun PostPROFUMO
then
    if [[ "$ProfumoSingularity" == "" ]]
    then
        log_Err_Abort "PROFUMO singularity container must be specified with --profumo-singularity"
    fi
    #allow things like docker://...
    if [[ "$ProfumoSingularity" != *://* && ! -e "$ProfumoSingularity" ]]
    then
        log_Err_Abort "PROFUMO singularity container not found: '$ProfumoSingularity'"
    fi
    if [[ "$RefImage" == "" ]]
    then
        log_Err_Abort "Reference image must be specified with --ref-image"
    fi
fi
if stepWillRun RunPROFUMO
then
    #preparing single-run data uses the output name for its across-run files, next to the per-run files
    if ((prepareInputs)) && [[ "$ConcatName" == "" && "@$fMRINames@" == *"@$OutputfMRIName@"* ]]
    then
        log_Err_Abort "when filtering or scaling single-run data, --output-fmri-name must not be the same as any run in --fmri-names: '$OutputfMRIName'"
    fi
    if [[ "$InitialMaps" != "" && ! -f "$InitialMaps" ]]
    then
        log_Err_Abort "PROFUMO initial maps file not found: '$InitialMaps'"
    fi
fi
if stepWillRun PostPROFUMO
then
    if [[ ! -f "$RefImage" ]]
    then
        log_Err_Abort "Reference image not found: '$RefImage'"
    fi
    if ! stepWillRun RunPROFUMO && [[ "$(ls -A "$PFMFolder/Analysis.pfm" 2>/dev/null)" == "" ]]
    then
        log_Err_Abort "PROFUMO output not found, run the RunPROFUMO step first: '$PFMFolder/Analysis.pfm'"
    fi
fi
if [[ "$MatlabMode" == "0" ]]
then
    compiledNeeded=()
    if stepWillRun RunPROFUMO && ((NumWishart > 0)); then compiledNeeded+=(ApplyWFProfumo); fi
    if stepWillRun PostPROFUMO; then compiledNeeded+=(PostPROFUMO); fi
    if stepWillRun GroupPFMs; then compiledNeeded+=(GroupPFMs); fi
    for funcName in ${compiledNeeded[@]+"${compiledNeeded[@]}"}
    do
        if [[ ! -f "$HCPPIPEDIR/PFM/scripts/Compiled_$funcName/run_$funcName.sh" ]]
        then
            log_Err_Abort "compiled matlab for $funcName not found, run PFM/scripts/Compile_MATLAB_code.sh or use a different --matlab-run-mode"
        fi
    done
fi

#print the (unescaped) path of every cifti file in a PROFUMO json config, one per line
function listConfigCiftis()
{
    perl -0777 -ne 'while (m{"((?:[^"\\]|\\.)*\.nii)"}g) { my $p = $1; $p =~ s{\\(.)}{$1}g; print "$p\n"; }' "$1"
}

#print the (unescaped) subject, run, and file path of every run in a PROFUMO json config, tab separated, one run per line
function listConfigRuns()
{
    perl -0777 -ne '
        my $str = qr{"((?:[^"\\]|\\.)*)"}s;
        while (m/$str\s*:\s*\{((?:[^"{}]|"(?:[^"\\]|\\.)*")*)\}/sg)
        {
            my ($subject, $runs) = ($1, $2);
            while ($runs =~ m/$str\s*:\s*$str/sg)
            {
                my @fields = ($subject, $1, $2);
                s{\\(.)}{$1}g for @fields;
                print join("\t", @fields), "\n";
            }
        }' "$1"
}

function getRunFile()
{
    echo "${StudyFolder}/$1/${AtlasSpaceFolder}/Results/$2/$2_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
}

#the concatenated file must contain exactly the selected runs, but we can only check the total length
function checkConcatLength()
{
    local subject="$1" concatFile concatTP nTP sumTP=0 fMRIName
    concatFile=$(getRunFile "$subject" "$ConcatName")
    concatTP=$(wb_command -file-information "$concatFile" -only-number-of-maps)
    for fMRIName in "${fMRINamesArray[@]}"
    do
        if runSelected "$subject" "$fMRIName"
        then
            nTP=$(wb_command -file-information "$(getRunFile "$subject" "$fMRIName")" -only-number-of-maps)
            sumTP=$((sumTP + nTP))
        fi
    done
    if ((sumTP != concatTP))
    then
        log_Err_Abort "subject $subject: the runs in both --fmri-names and --profumo-config have $sumTP total timepoints, but '$concatFile' has $concatTP.  They must be exactly the concatenated runs, with --fmri-names in the same order (see global/scripts/ExtractFromMRFIXConcat.sh for making a concatenated file from a subset of runs)"
    fi
}

#choose the runs to use once, so that all steps agree: they must be in --subject-list, --fmri-names, and --profumo-config, and exist
#selectedRuns has the same indices as Subjlist, each element is like "@run1@run2@" (mac's old bash doesn't have associative arrays)
selectedRuns=()
selectedInd=0
function runSelected()
{
    local tries=0
    #start from the previous subject, because this is generally called with the subjects in order
    while [[ "${Subjlist[selectedInd]}" != "$1" ]]
    do
        selectedInd=$(((selectedInd + 1) % ${#Subjlist[@]}))
        tries=$((tries + 1))
        if ((tries >= ${#Subjlist[@]})); then return 1; fi
    done
    [[ "${selectedRuns[selectedInd]}" == *"@$2@"* ]]
}

tempfiles_create "pfm_configruns_XXXXXX.txt" configRuns
listConfigRuns "$ProfumoConfig" > "$configRuns"
if ((prepareInputs)) && stepWillRun RunPROFUMO
then
    #we make our own config in this case, so don't silently ignore anything in the user's config
    while IFS=$'\t' read -r Subject fMRIName filePath
    do
        if [[ "@$SubjlistRaw@" != *"@$Subject@"* || "@$fMRINames@" != *"@$fMRIName@"* ]]
        then
            log_Err_Abort "--profumo-config contains subject '$Subject' run '$fMRIName', which is not in --subject-list and --fmri-names"
        fi
        origFile=$(getRunFile "$Subject" "$fMRIName")
        if [[ "$(readlink -m "$filePath")" != "$(readlink -m "$origFile")" ]]
        then
            log_Err_Abort "filtering and scaling use '$origFile', but --profumo-config has a different file for subject '$Subject' run '$fMRIName': '$filePath'"
        fi
        if [[ ! -f "$origFile" ]]
        then
            log_Err_Abort "file in --profumo-config not found: '$filePath'"
        fi
    done < "$configRuns"
fi
selectedSubjects=""
selectionText=""
for ((i = 0; i < ${#Subjlist[@]}; ++i))
do
    Subject="${Subjlist[i]}"
    selectedRuns[i]="@"
    excluded=""
    subjConfigRuns="@$(matchsubj="$Subject" awk -F '\t' '$1 == ENVIRON["matchsubj"] {printf "%s@", $2}' "$configRuns")"
    for fMRIName in "${fMRINamesArray[@]}"
    do
        if [[ -f "$(getRunFile "$Subject" "$fMRIName")" ]]
        then
            if [[ "$subjConfigRuns" == *"@$fMRIName@"* ]]
            then
                selectedRuns[i]+="$fMRIName@"
            else
                excluded+=" $fMRIName"
            fi
        fi
    done
    if [[ "$excluded" != "" ]]
    then
        log_Warn "subject $Subject: excluding runs that aren't in --profumo-config:$excluded"
    fi
    if [[ "${selectedRuns[i]}" != "@" ]]
    then
        selectedSubjects+="${selectedSubjects:+@}$Subject"
        selectionText+=" $Subject:${selectedRuns[i]}"
        if [[ "$excluded" != "" && "$ConcatName" != "" && -f "$(getRunFile "$Subject" "$ConcatName")" ]]
        then
            #RSN regression uses the concatenated file, so it must not contain the excluded runs
            checkConcatLength "$Subject"
        fi
    fi
done
if [[ "$selectedSubjects" == "" ]]
then
    log_Err_Abort "no existing runs are in all of --subject-list, --fmri-names, and --profumo-config, the config must use the same subject and run names"
fi

#make a cifti with normalized vertex areas on the surface and ones in the voxels, sets tmp_VAgray_file
#use a single-map file as the template, so the junk volume file is small
function makeVAgray()
{
    local subject="$1" template="$2" tmp_jnk_file tmp_roi_file
    local VAnorm="${StudyFolder}/${subject}/${T1wFolder}/fsaverage_LR${LowResMesh}k/${subject}.midthickness${RegString}_va_norm.${LowResMesh}k_fs_LR.dscalar.nii"
    tempfiles_create "tmp_VAgray_XXXXXX.dscalar.nii" tmp_VAgray_file
    tempfiles_create "tmp_jnk_XXXXXX.nii.gz" tmp_jnk_file
    tempfiles_create "tmp_roi_XXXXXX.nii.gz" tmp_roi_file
    wb_command -cifti-separate "$template" COLUMN -volume-all "$tmp_jnk_file" -roi "$tmp_roi_file" -crop
    wb_command -cifti-create-dense-from-template "$template" "$tmp_VAgray_file" -cifti "$VAnorm" -volume-all "$tmp_roi_file" -from-cropped
}

#true if the file is little-endian nifti-2 with its data 16-byte aligned
function isAlignedCifti2()
{
    perl -e 'open(my $f, "<:raw", $ARGV[0]) or die "unable to open $ARGV[0]\n"; my $h; (read($f, $h, 176) // 0) == 176 or exit 1;
        exit((unpack("l<", $h) == 540 && unpack("q<", substr($h, 168, 8)) % 16 == 0) ? 0 : 1);' "$1"
}

#add a folder to the container bind mounts, unless something already covers it
bindArgs=()
boundDirs=()
function addBind()
{
    local dir boundDir
    dir=$(cd -- "$1" && pwd) || log_Err_Abort "folder not found: '$1'"
    if [[ "$dir" == "/" ]]
    then
        return 0
    fi
    for boundDir in ${boundDirs[@]+"${boundDirs[@]}"}
    do
        if [[ "$dir/" == "$boundDir"/* ]]
        then
            return 0
        fi
    done
    boundDirs+=("$dir")
    bindArgs+=(--bind "$dir")
}
#the parent folder may be /, which can't be bound, so also do the study folder itself
addBind "$(dirname "$StudyFolder")"
addBind "$StudyFolder"


for ((stepInd = startInd; stepInd <= stopAfterInd; ++stepInd))
do
    stepName="${pipelineSteps[stepInd]}"
    case "$stepName" in
        (RunPROFUMO)
            log_Msg "Running PROFUMO analysis step"

            # Validate required PROFUMO parameters
            if [[ "$ProfumoConfig" == "" ]]
            then
                log_Err_Abort "PROFUMO config file must be specified with --profumo-config"
            fi

            mkdir -p "$PFMFolder"

            ProfumoConfigToUse="${ProfumoConfig}"
            if ((prepareInputs))
            then
                if ((NumWishart > 0))
                then
                    WFDir="${PFMFolder}/WishartFilter_WF${NumWishart}"
                    prepSuffix="WF"
                else
                    WFDir="${PFMFolder}/ScaledInputs"
                    prepSuffix="scaled"
                fi
                # Kept WF files are only reused if they were completed with the same settings and the inputs haven't changed since.
                # wfDoneFile is written last, so an interrupted run is never mistaken for a complete one
                wfDoneFile="${WFDir}/wishart_settings.txt"
                wfSettings="runs=$selectionText
concat=$ConcatName
outname=$OutputfMRIName
reg=$RegName
proc=$fMRIProcSTRING
mesh=$LowResMesh
wishart=$NumWishart
varnorm=$VarNormBool
vaweight=$VAweightBool"
                wfComplete=false
                if [[ -f "$wfDoneFile" && "$(cat "$wfDoneFile")" == "$wfSettings" ]]
                then
                    wfComplete=true
                fi
                for Subject in "${Subjlist[@]}"
                do
                    for fMRIName in "${fMRINamesArray[@]}"
                    do
                        inputFile="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
                        wfFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii"
                        if runSelected "$Subject" "$fMRIName" && [[ ! -f "$wfFile" || "$inputFile" -nt "$wfDoneFile" || "${inputFile%.dtseries.nii}_vn.dscalar.nii" -nt "$wfDoneFile" ]]
                        then
                            wfComplete=false
                            break 2
                        fi
                    done
                    concatBase="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${ConcatName}/${ConcatName}_Atlas${RegString}_${fMRIProcSTRING}"
                    if [[ "$ConcatName" != "" ]] && [[ "${concatBase}.dtseries.nii" -nt "$wfDoneFile" || "${concatBase}_vn.dscalar.nii" -nt "$wfDoneFile" ]]
                    then
                        wfComplete=false
                        break
                    fi
                done

                if $wfComplete && [[ $KeepWishartBool == 1 ]]; then
                    log_Msg "prepared input files already exist in ${WFDir}"
                else
                    log_Msg "Preparing PROFUMO inputs: Wishart distributions ${NumWishart}, variance normalization ${VarNormBool}, vertex area weighting ${VAweightBool}"
                    # don't let files from different settings or an interrupted run get mixed in
                    rm -rf "${WFDir}"
                    for Subject in "${Subjlist[@]}"
                    do
                        if [[ "@$selectedSubjects@" != *"@$Subject@"* ]]
                        then
                            continue
                        fi
                        mkdir -p "${WFDir}/${Subject}"

                        if [[ "$ConcatName" != "" ]] # multi_run data
                        then
                            # Use already concatenated file
                            concatFile="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${ConcatName}/${ConcatName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
                            clean_VN="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${ConcatName}/${ConcatName}_Atlas${RegString}_${fMRIProcSTRING}_vn.dscalar.nii"
                            concatOutFile="${WFDir}/${Subject}/${ConcatName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii"
                            if [[ ! -f "$concatFile" ]]
                            then
                                log_Warn "concatenated file not found for subject $Subject, skipping: '$concatFile'"
                            else
                                # splitting is only correct if the runs are exactly what was concatenated
                                checkConcatLength "$Subject"

                                if ((NumWishart > 0))
                                then
                                    log_Msg "Applying Wishart filter to concat file for subject $Subject"
                                    "$HCPPIPEDIR"/PFM/scripts/ApplyWFProfumo.sh \
                                        --input="$concatFile" \
                                        --output="$concatOutFile" \
                                        --num-wishart="$NumWishart" \
                                        --matlab-run-mode="$MatlabMode"
                                else
                                    concatOutFile="$concatFile"
                                fi

                                if ((VAweightBool)); then
                                    VAtemplate="$clean_VN"
                                    if [[ ! -f "$VAtemplate" ]]
                                    then
                                        #the _vn file isn't required if only weighting by vertex area, so make another single-map file to use as the template
                                        tempfiles_create "tmp_VAtemplate_XXXXXX.dscalar.nii" VAtemplate
                                        wb_command -cifti-reduce "$concatFile" MEAN "$VAtemplate"
                                    fi
                                    makeVAgray "$Subject" "$VAtemplate"
                                fi

                                # Split back into individual runs and restore means
                                cumTP=0
                                for fMRIName in "${fMRINamesArray[@]}"
                                do
                                    origFile="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
                                    if runSelected "$Subject" "$fMRIName"
                                    then
                                        nTP=$(wb_command -file-information "$origFile" -only-number-of-maps)
                                        startIdx=$((cumTP + 1))
                                        endIdx=$((cumTP + nTP))
                                        outFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii"
                                        wb_command -cifti-merge "$outFile" -cifti "$concatOutFile" -index "$startIdx" -up-to "$endIdx" # naive splitting

                                        ## The concatenated timeseries are intensity normalized and differences in unstructured noise variance between runs and the means have been removed.
                                        #  For model-free analyses (i.e., not task-GLM) that prefer single runs, it is best to simply deconcatenate the runs.  
                                        #  If variance normalization is desired, use the same _clean_vn file from the concatenated folder for each run, rather than the original _vn files, 
                                        #  which may cause extreme values in areas of little or no signal and require more complex handling.
                                        if ((VarNormBool)); then
                                            log_Msg "Normalizing variance"
                                            wb_command -cifti-math "(TCS / clean_VN)" "${outFile}" \
                                                -var TCS "${outFile}" \
                                                -var clean_VN "${clean_VN}" -select 1 1 -repeat
                                        fi

                                        if ((VAweightBool)); then
                                            log_Msg "Weighting data by average vertex areas"
                                            wb_command -cifti-math "(TCS * VA)" "${outFile}" \
                                                -var TCS "${outFile}" \
                                                -var VA "${tmp_VAgray_file}" -select 1 1 -repeat
                                        fi

                                        cumTP=$endIdx
                                    fi  # if runSelected
                                done  # for fMRIName in "${fMRINamesArray[@]}"
                            fi  # if [[ -f "$concatFile" ]]
                        elif ((NumWishart == 0)) # single run data, scaling only
                        then
                            # Give the same result as the Wishart code below would without the filtering step, but no need to concatenate:
                            # normalize each run by its own _vn file, and restore the grand mean divided by the average _vn
                            existingRuns=()
                            meanArray=()
                            vnArray=()
                            for fMRIName in "${fMRINamesArray[@]}"
                            do
                                runBase="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}"
                                if runSelected "$Subject" "$fMRIName"
                                then
                                    if ((VarNormBool)) && [[ ! -f "${runBase}_vn.dscalar.nii" ]]
                                    then
                                        log_Err_Abort "variance normalization of single-run data requires the per-run variance normalization file '${runBase}_vn.dscalar.nii'"
                                    fi
                                    runMeanFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_mean.dscalar.nii"
                                    wb_command -cifti-reduce "${runBase}.dtseries.nii" MEAN "$runMeanFile"
                                    existingRuns+=("$fMRIName")
                                    meanArray+=(-cifti "$runMeanFile")
                                    vnArray+=(-cifti "${runBase}_vn.dscalar.nii")
                                fi
                            done # for fMRIName in "${fMRINamesArray[@]}"

                            if ((${#existingRuns[@]} > 0))
                            then
                                if ((VAweightBool)); then
                                    makeVAgray "$Subject" "$runMeanFile"
                                fi
                                concatMeanFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}_mean.dscalar.nii"
                                concatVNFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}_vn.dscalar.nii"
                                if ((VarNormBool)); then
                                    wb_command -cifti-average "$concatMeanFile" "${meanArray[@]}"
                                    wb_command -cifti-average "$concatVNFile" "${vnArray[@]}"
                                fi
                                for fMRIName in "${existingRuns[@]}"
                                do
                                    runBase="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}"
                                    mathExpr="TCS"
                                    mathVars=(-var TCS "${runBase}.dtseries.nii")
                                    if ((VarNormBool)); then
                                        mathExpr="(TCS - MEAN) / RUNVN + GRANDMEAN / VN"
                                        mathVars+=(-var MEAN "${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_mean.dscalar.nii" -select 1 1 -repeat
                                            -var RUNVN "${runBase}_vn.dscalar.nii" -select 1 1 -repeat
                                            -var GRANDMEAN "$concatMeanFile" -select 1 1 -repeat
                                            -var VN "$concatVNFile" -select 1 1 -repeat)
                                    fi
                                    if ((VAweightBool)); then
                                        mathExpr="($mathExpr) * VA"
                                        mathVars+=(-var VA "$tmp_VAgray_file" -select 1 1 -repeat)
                                    fi
                                    log_Msg "Scaling $fMRIName for subject $Subject"
                                    wb_command -cifti-math "$mathExpr" "${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii" "${mathVars[@]}"
                                done # for fMRIName in "${existingRuns[@]}"
                            fi  # if ((${#existingRuns[@]} > 0))
                        else # single run data, Wishart filtering
                            # No pre-existing concat file, so build one ourselves, as in hcp_fix_multi_run:
                            # demean and variance normalize each run by its own _vn file, concatenate,
                            # then un-variance normalize by the average of the runs' _vn files and
                            # restore the grand mean, so WF sees one series with consistent noise variance.
                            demeanVNArray=()
                            meanArray=()
                            vnArray=()
                            for fMRIName in "${fMRINamesArray[@]}"
                            do
                                origFile="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
                                if runSelected "$Subject" "$fMRIName"
                                then
                                    runVN="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_vn.dscalar.nii"
                                    if [[ ! -f "$runVN" ]]
                                    then
                                        log_Err_Abort "single-run data requires the per-run variance normalization file '$runVN'"
                                    fi
                                    runMeanFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_mean.dscalar.nii"
                                    runDemeanVNFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_demean_vn.dtseries.nii"
                                    wb_command -cifti-reduce "$origFile" MEAN "$runMeanFile"
                                    wb_command -cifti-math "(TCS - MEAN) / VN" "$runDemeanVNFile" \
                                        -var TCS "$origFile" \
                                        -var MEAN "$runMeanFile" -select 1 1 -repeat \
                                        -var VN "$runVN" -select 1 1 -repeat
                                    demeanVNArray+=(-cifti "$runDemeanVNFile")
                                    meanArray+=(-cifti "$runMeanFile")
                                    vnArray+=(-cifti "$runVN")
                                fi
                            done # for fMRIName in "${fMRINamesArray[@]}"

                            if ((${#demeanVNArray[@]} > 0))
                            then
                                concatDemeanVNFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}_demean_vn.dtseries.nii"
                                concatMeanFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}_mean.dscalar.nii"
                                concatVNFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}_vn.dscalar.nii"
                                concatInFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
                                concatOutFile="${WFDir}/${Subject}/${OutputfMRIName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii"

                                wb_command -cifti-merge "$concatDemeanVNFile" "${demeanVNArray[@]}"
                                wb_command -cifti-average "$concatMeanFile" "${meanArray[@]}"
                                wb_command -cifti-average "$concatVNFile" "${vnArray[@]}"
                                wb_command -cifti-math "(TCS * VN) + MEAN" "$concatInFile" \
                                    -var TCS "$concatDemeanVNFile" \
                                    -var VN "$concatVNFile" -select 1 1 -repeat \
                                    -var MEAN "$concatMeanFile" -select 1 1 -repeat

                                log_Msg "Applying Wishart filter to concatenated single-run data for subject $Subject"
                                "$HCPPIPEDIR"/PFM/scripts/ApplyWFProfumo.sh \
                                    --input="$concatInFile" \
                                    --output="$concatOutFile" \
                                    --num-wishart="$NumWishart" \
                                    --matlab-run-mode="$MatlabMode"

                                if ((VAweightBool)); then
                                    makeVAgray "$Subject" "$concatVNFile"
                                fi

                                # Split back into runs. The WF output keeps the grand mean and average-VN
                                # scaling, so (like the multi-run branch) runs are simply deconcatenated.
                                # If VN is requested, reapply the average VN, analogous to _clean_vn for multi-run.
                                cumTP=0
                                for fMRIName in "${fMRINamesArray[@]}"
                                do
                                    origFile="${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${fMRIName}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii"
                                    if runSelected "$Subject" "$fMRIName"
                                    then
                                        nTP=$(wb_command -file-information "$origFile" -only-number-of-maps)
                                        startIdx=$((cumTP + 1))
                                        endIdx=$((cumTP + nTP))
                                        outFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii"
                                        wb_command -cifti-merge "$outFile" -cifti "$concatOutFile" -index "$startIdx" -up-to "$endIdx" # naive splitting

                                        if ((VarNormBool)); then
                                            log_Msg "Normalizing variance by the average of the runs' VN files"
                                            wb_command -cifti-math "(TCS / VN)" "${outFile}" \
                                                -var TCS "${outFile}" \
                                                -var VN "${concatVNFile}" -select 1 1 -repeat
                                        fi

                                        if ((VAweightBool)); then
                                            log_Msg "Weighting data by average vertex areas"
                                            wb_command -cifti-math "(TCS * VA)" "${outFile}" \
                                                -var TCS "${outFile}" \
                                                -var VA "${tmp_VAgray_file}" -select 1 1 -repeat
                                        fi

                                        cumTP=$endIdx
                                    fi  # if runSelected
                                done  # for fMRIName in "${fMRINamesArray[@]}"
                            fi  # if ((${#demeanVNArray[@]} > 0))
                        fi  # if [[ "$ConcatName" != "" ]] / elif, else (single-run data)
                    done  # for Subject in "${Subjlist[@]}"
                    echo "$wfSettings" > "$wfDoneFile"
                fi  # if $wfComplete && [[ $KeepWishartBool == 1 ]]

                # Build JSON pointing at the prepared files
                ProfumoConfigToUse="${WFDir}/wishart_dataLocations.json"
                echo '{' > "$ProfumoConfigToUse"
                haveSubject=0
                for Subject in "${Subjlist[@]}"
                do
                    runLines=""
                    for fMRIName in "${fMRINamesArray[@]}"
                    do
                        WFFile="${WFDir}/${Subject}/${fMRIName}_Atlas${RegString}_${fMRIProcSTRING}_${prepSuffix}.dtseries.nii"
                        if [[ -f "$WFFile" ]]
                        then
                            if [[ "$runLines" != "" ]]
                            then
                                runLines+=$',\n'
                            fi
                            runLines+=$'\t\t'"\"$fMRIName\": \"$WFFile\""
                        fi
                    done
                    if [[ "$runLines" == "" ]]
                    then
                        log_Warn "no prepared input files for subject $Subject, leaving them out of PROFUMO"
                        continue
                    fi
                    if ((haveSubject))
                    then
                        echo "," >> "$ProfumoConfigToUse"
                    fi
                    echo -n $'\t'"\"$Subject\": {"$'\n'"$runLines"$'\n\t}' >> "$ProfumoConfigToUse"
                    haveSubject=1
                done
                echo $'\n}' >> "$ProfumoConfigToUse"
                if ((! haveSubject))
                then
                    log_Err_Abort "no filtered or scaled input data was found or created for any subject"
                fi
                log_Msg "PROFUMO input preparation complete"
            fi


            # Set up PROFUMO paths
            PFM_PATH="${PFMFolder}/Analysis.pfm"
            RESULTS_PATH="${PFMFolder}/Results.ppp"

            # Calculate low rank data parameter
            LowRankData=$((PFMdim * 5))

            # remove previous outputs, because PROFUMO otherwise creates "+" files instead of overwriting
            # only remove things this pipeline generates, the user may keep the config, initial maps, etc in the same folder
            for inputFile in "$ProfumoConfig" "$InitialMaps" "$RefImage"
            do
                if [[ "$inputFile" != "" && "$(readlink -f "$inputFile")" == "$(readlink -f "$PFMFolder")"/@(Analysis.pfm|Results.ppp)*/* ]]
                then
                    log_Err_Abort "input file is inside a previous output folder that would be removed, please copy it elsewhere: '$inputFile'"
                fi
            done
            log_Msg "Removing any previous PFM outputs in ${PFMFolder}"
            rm -rf "${PFMFolder}"/Analysis.pfm* "${PFMFolder}"/Results.ppp*
            rm -f "${PFMFolder}"/PFM_{TCSMASK,TCS,AVGTCS,ABSAVGTCS,Spectra}_"${PFMdim}".sdseries.nii \
                "${PFMFolder}"/PFM_{Maps,VolMaps}_"${PFMdim}".dscalar.nii \
                "${PFMFolder}"/PFM_stats_"${PFMdim}".wb_annsub.csv

            # PROFUMO needs 16-byte aligned cifti-2, but older versions of cifti-matlab wrote files with 8-byte alignment.
            # Never modify the original data, instead make converted copies of only the files that need it, and a config that uses them
            ConvertedDir="${PFMFolder}/ConvertedInputs"
            rm -rf "$ConvertedDir"
            if ((! prepareInputs))
            then
                tempfiles_create "pfm_convert_XXXXXX.txt" convertMap
                numConverted=0
                while IFS= read -r filePath
                do
                    if [[ ! -f "$filePath" ]]
                    then
                        log_Err_Abort "file listed in PROFUMO config does not exist: '$filePath'"
                    fi
                    if ! isAlignedCifti2 "$filePath"
                    then
                        mkdir -p "$ConvertedDir"
                        numConverted=$((numConverted + 1))
                        convertedFile="${ConvertedDir}/${numConverted}_$(basename "$filePath")"
                        wb_command -file-convert -cifti-version-convert "$filePath" 2 "$convertedFile"
                        printf '%s\t%s\n' "$filePath" "$convertedFile" >> "$convertMap"
                    fi
                done < <(listConfigCiftis "$ProfumoConfig")
                if ((numConverted > 0))
                then
                    log_Msg "made converted copies of $numConverted input files in $ConvertedDir"
                    ProfumoConfigToUse="${ConvertedDir}/converted_dataLocations.json"
                    perl -0777 -pe 'BEGIN { local $/ = "\n"; open(my $f, "<", shift @ARGV) or die; while (<$f>) { chomp; my ($from, $to) = split /\t/; $map{$from} = $to; } }
                        s{"((?:[^"\\]|\\.)*\.nii)"}{ my $orig = $1; my $p = $orig; $p =~ s/\\(.)/$1/g; "\"" . ($map{$p} // $orig) . "\"" }ge' \
                        "$convertMap" "$ProfumoConfig" > "$ProfumoConfigToUse"
                fi
            fi

            # PROFUMO does not create its own output directory; it aborts if Analysis.pfm is missing
            mkdir -p "${PFM_PATH}"

            # make sure the container can see all of the inputs and outputs
            if [[ "$InitialMaps" != "" ]]
            then
                addBind "$(dirname "$InitialMaps")"
            fi
            addBind "$PFMFolder"
            addBind "$(dirname "$ProfumoConfigToUse")"
            while IFS= read -r dataDir
            do
                addBind "$dataDir"
            done < <(listConfigCiftis "$ProfumoConfigToUse" | sed 's|/[^/]*$||' | sort -u)

            # log_Msg "Running PROFUMO decomposition with dimension ${PFMdim}"
            cmd=(apptainer exec "${bindArgs[@]}" \
                --env PROFUMODIR=/opt/profumo \
                --env PYTHONNOUSERSITE=1 \
                "${ProfumoSingularity}" \
                /opt/profumo/C++/PROFUMO "${ProfumoConfigToUse}" \
                "${PFMdim}" "${PFM_PATH}" \
                --useHRF "${TR}" --covModel "${CovModel}" --dofCorrection "${DOFCorrection}" \
                --nThreads "${ProfumoThreads}" --lowRankData "${LowRankData}" --randomSeed "${RandomSeed}" \
                --multiStartIterations "${MultiStartIterations}")
            if ((LoadSequentiallyBool))
            then
                cmd+=(--loadSequentially)
            fi
            if [[ "$InitialMaps" != "" ]]
            then
                cmd+=(--initialMaps "$InitialMaps")
            fi
            log_Msg "running command: ${cmd[*]}"
            "${cmd[@]}"

            rm -rf "$ConvertedDir"

            #Cleanup prepared input files
            if ((prepareInputs))
            then
                if ((KeepWishartBool))
                then
                    log_Msg "Keeping prepared input files in ${WFDir}"
                else
                    log_Msg "Cleaning up prepared input files"
                    rm -rf "${WFDir}"
                fi
            fi          
            ;;

        (PostPROFUMO)
            log_Msg "Running PROFUMO postprocessing"
            PFM_PATH="${PFMFolder}/Analysis.pfm"
            RESULTS_PATH="${PFMFolder}/Results.ppp"
            REAL_REF_IMAGE=$(readlink -f "${RefImage}")

            addBind "$PFMFolder"
            addBind "$(dirname "$REAL_REF_IMAGE")"

            # Remove any existing Results.ppp directory 
            # so postprocess_results.py writes fresh output to Results.ppp
            if [[ -d "${PFMFolder}/Results.ppp" ]]
            then
                log_Warn "Results.ppp folder ${PFMFolder}/Results.ppp already exists, clearing before postprocessing"
                rm -rf "${PFMFolder}"/Results.ppp
            fi

            cmd=(apptainer exec "${bindArgs[@]}" \
                --env PROFUMODIR=/opt/profumo \
                --env PYTHONNOUSERSITE=1 \
                "${ProfumoSingularity}" \
                /opt/fsl/fslpython/envs/profumo/bin/python3 /opt/profumo/Python/postprocess_results.py \
                --web-report \
                "${PFM_PATH}" \
                "${RESULTS_PATH}" \
                "${REAL_REF_IMAGE}")
            log_Msg "Running command: ${cmd[*]}"
            "${cmd[@]}"

            #PostPROFUMO.m uses the runs that have PROFUMO outputs, so make sure they are the selected runs
            for Subject in "${Subjlist[@]}"
            do
                if [[ "$ConcatName" != "" && ! -f "$(getRunFile "$Subject" "$ConcatName")" ]]
                then
                    continue # skipped by PostPROFUMO.m
                fi
                for fMRIName in "${fMRINamesArray[@]}"
                do
                    haveTCS=0
                    if [[ -f "${RESULTS_PATH}/TimeCourses/sub-${Subject}_run-${fMRIName}.csv" ]]; then haveTCS=1; fi
                    isSelected=0
                    if runSelected "$Subject" "$fMRIName"; then isSelected=1; fi
                    if ((haveTCS != isSelected))
                    then
                        log_Err_Abort "the PROFUMO results in '$PFM_PATH' don't match the current run selection for subject $Subject run $fMRIName (in results: $haveTCS, selected: $isSelected), rerun the RunPROFUMO step or use the same --profumo-config, --subject-list, and --fmri-names"
                    fi
                done
            done

            log_Msg "Running PostPROFUMO step"
            "$HCPPIPEDIR"/PFM/scripts/PostPROFUMO.sh \
                --study-folder="$StudyFolder" \
                --subject-list="$selectedSubjects" \
                --fmri-names="$fMRINames" \
                --concat-name="$ConcatName" \
                --proc-string="_Atlas${RegString}_${fMRIProcSTRING}" \
                --output-fmri-name="$OutputfMRIName" \
                --output-string="$OutputSTRING" \
                --surf-reg-name="$RegName" \
                --low-res-mesh="$LowResMesh" \
                --profumo-tr="$TR" \
                --pfm-folder="$PFMFolder" \
                --variance-normalize="$VarNormBool" \
                --weight-vertex-areas="$VAweightBool" \
                --matlab-run-mode="$MatlabMode"

            ;;
        (RSNRegression)
            log_Msg "Running RSNRegression step"

            # Set up template paths            
            for Subject in "${Subjlist[@]}"
            do
                if [[ "$ConcatName" != "" ]]
                then
                    fMRINamesForSub=""
                    #if not found, let the conditional that checks for empty string print a message about skipping the subject
                    if [[ "@$selectedSubjects@" == *"@$Subject@"* && -f "${StudyFolder}/${Subject}/${AtlasSpaceFolder}/Results/${ConcatName}/${ConcatName}_Atlas${RegString}_${fMRIProcSTRING}.dtseries.nii" ]]
                    then
                        fMRINamesForSub="${ConcatName}"
                    fi
                else 
                    # Build list of existing fMRI files for this subject (same logic as your example)
                    fMRINamesForSub=""
                    for fMRIName in "${fMRINamesArray[@]}"
                    do
                        if runSelected "$Subject" "$fMRIName"
                        then
                            if [[ "$fMRINamesForSub" != "" ]]
                            then
                                fMRINamesForSub="${fMRINamesForSub}@${fMRIName}"
                            else
                                fMRINamesForSub="${fMRIName}"
                            fi
                        fi
                    done
                fi

                if [[ "$fMRINamesForSub" == "" ]]
                then
                    log_Warn "No valid fMRI runs found for subject $Subject, skipping"
                    continue
                fi

                # Set maps for dual regression
                GroupMaps="${PFMFolder}/Results.ppp/Maps/Group.dscalar.nii"

                # Build RSN regression command 
                rsn_cmd=("$HCPPIPEDIR"/global/scripts/RSNregression.sh
                    --study-folder="$StudyFolder"
                    --subject="$Subject"
                    --subject-timeseries="$fMRINamesForSub" # "$fMRINamesForSub"
                    --surf-reg-name="$RegName"
                    --low-res="$LowResMesh"
                    --proc-string="_$fMRIProcSTRING"
                    --method="dual"
                    --output-string="$OutputSTRING"
                    --output-spectra="$RunsXNumTimePoints"
                    --volume-template-cifti="$VolumeTemplateFile"
                    --output-z=1
                    --fix-legacy-bias="$FixLegacyBias"
                    --scale-factor="$ScaleFactor"
                    --group-maps="$GroupMaps"
                    --matlab-run-mode="$MatlabMode"
                )

                # Queue parallel job
                par_addjob "${rsn_cmd[@]}"
            done

            # Run the jobs
            par_runjobs "$parLimit"
            ;;
        (GroupPFMs)
            log_Msg "Running GroupPFMs step"
            "$HCPPIPEDIR"/PFM/scripts/GroupPFMs.sh \
                --study-folder="$StudyFolder" \
                --subject-list="$selectedSubjects" \
                --pfm-dimension="$PFMdim" \
                --output-string="$OutputSTRING" \
                --surf-reg-name="$RegName" \
                --low-res-mesh="$LowResMesh" \
                --runs-timepoints="$RunsXNumTimePoints" \
                --pfm-folder="$PFMFolder" \
                --matlab-run-mode="$MatlabMode"
            ;;
        (*) #NOTE: this case MUST be last
            log_Err_Abort "internal error: unimplemented pipeline step '$stepName'"
            ;;
    esac
    log_Msg "step $stepName complete"
done
