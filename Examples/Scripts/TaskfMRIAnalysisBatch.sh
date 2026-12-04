#!/bin/bash 

get_batch_options() {
    local arguments=("$@")

    command_line_specified_study_folder=""
    command_line_specified_subj=""
    command_line_specified_run_local="FALSE"

    local index=0
    local numArgs=${#arguments[@]}
    local argument

    while [ ${index} -lt ${numArgs} ]; do
        argument=${arguments[index]}

        case ${argument} in
            --StudyFolder=*)
                command_line_specified_study_folder=${argument#*=}
                index=$(( index + 1 ))
                ;;
            --Subjlist=*)
                command_line_specified_subj=${argument#*=}
                index=$(( index + 1 ))
                ;;
            --runlocal)
                    command_line_specified_run_local="TRUE"
                    index=$(( index + 1 ))
                    ;;
            *)
                echo ""
                echo "ERROR: Unrecognized Option: ${argument}"
                echo ""
                exit 1
                ;;
        esac
    done
}

prepare_fsf_file() {
    local Level Suffix Path Task
    local -a Suffixes Sessions

    IFS=@ read -r -a Suffixes <<< "$SessionSuffix"
    LevelOneFSFs=""
    LevelTwoFSFs=""
    LevelOneTasks=""
    LevelTwoTask=""
    LevelOneDesignNames=""
    LevelTwoDesignName=""

    for Level in 1 2; do
        if [[ "$Level" == 1 ]]; then
            Sessions=("${Suffixes[@]}")
        else
            Sessions=("")
        fi

        for Suffix in "${Sessions[@]}"; do
            if [[ "$Level" == 1 ]]; then
                Path="$LevelOneFsfPattern"
            else
                Path="$LevelTwoFsfPattern"
            fi

            Path=${Path//\{StudyFolder\}/$StudyFolder}
            Path=${Path//\{Subject\}/$Subject}
            Path=${Path//\{Task\}/$TaskName}
            local DesignString=""
            if [ "$FsfDesign" != "NONE" ]; then
                DesignString="_${FsfDesign}"
            fi
            Path=${Path//\{FsfDesign\}/$DesignString}
            Path=${Path//\{Session\}/$Suffix}
            Path=${Path//\{NumSubjects\}/$NumSubjects}
            Path=${Path//\{FSFprocstring\}/$FSFprocstring}

            if [[ "$Level" == 1 ]]; then
                Task=${LevelOneTaskPattern//\{Task\}/$TaskName}
                Task=${Task//\{Session\}/$Suffix}

                LevelOneTasks+="${LevelOneTasks:+@}${Task}"
                LevelOneFSFs+="${LevelOneFSFs:+@}${Path}"
                LevelOneDesignNames+="${LevelOneDesignNames:+@}${Task}${DesignString}"
            else
                LevelTwoTask=${LevelTwoTaskPattern//\{Task\}/$TaskName}
                LevelTwoFSFs="$Path"
                LevelTwoDesignName="${LevelTwoTask}${DesignString}"
            fi
        done
    done
}

get_batch_options "$@"

StudyFolder="${HOME}/projects/HCPpipelines_ExampleData" #Location of Subject folders (named by subjectID)
Subjlist="100307 100610" #Space delimited list of subject IDs
EnvironmentScript="${HOME}/projects/HCPpipelines/Examples/Scripts/SetUpHCPPipeline.sh"

source "$EnvironmentScript"

#NOTE: syntax for QUEUE has changed compared to earlier pipeline releases,
#DO NOT include "-q " at the beginning
#default to no queue, implying run local
QUEUE=""
#QUEUE="hcp_priority.q"

# Assign variables
LowResMesh="32" # Cerebral-cortex CIFTI mesh;
SmoothingList="2" #Space delimited list for setting different final smoothings.  2mm is no more smoothing (above minimal preprocessing pipelines grayordinates smoothing).  Smoothing is added onto minimal preprocessing smoothing to reach desired amount
GrayOrdinatesResolution="2" #2mm if using HCP minimal preprocessing pipeline outputs
OriginalSmoothingFWHM="2" #2mm if using HCP minimal preprocessing pipeline outputes
Confound="NONE" #File located in ${SubjectID}/MNINonLinear/Results/${fMRIName} or NONE
HighpassFilter="200" #Use 2000 for linear detrend, 200 is default for HCP task fMRI, NONE to turn off
VolumeBasedProcessing="NO" #YES or NO. CAUTION: Only use YES if you want unconstrained volumetric blurring of your data, otherwise set to NO for faster, less biased, and more senstive processing (grayordinates results do not use unconstrained volumetric blurring and are always produced).  
RegNames="MSMAll" # Use NONE to use the default cerebral-cortex surface registration
ProcSTRING="hp0_clean_rclean_tclean" #Any preprocessing beyond CIFTI mapping and surface registration, e.g. spatial and temporal ICA cleanup or NONE
ParcellationList="NONE" # Use NONE to perform dense analysis, non-greyordinates parcellations are not supported because they are not valid for cerebral cortex.  Parcellation superseeds smoothing (i.e. smoothing is done)
ParcellationFileList="NONE" # Absolute path the parcellation dlabel file.  Also accepts NONE when the ptseries already exists and does not need to be generated.
HippocampalOutput="YES" # Set to YES to also run hippocampal analysis
SessionSuffix="RL@LR" # @ delimited fMRI runs of the same subject. Examples: RL, 1@2@3@4, AC@PC@AP2

TaskNameList=""
TaskNameList="${TaskNameList} EMOTION"
TaskNameList="${TaskNameList} GAMBLING"
TaskNameList="${TaskNameList} LANGUAGE"
TaskNameList="${TaskNameList} MOTOR"
TaskNameList="${TaskNameList} RELATIONAL"
TaskNameList="${TaskNameList} SOCIAL"
TaskNameList="${TaskNameList} WM"

if [ -n "${command_line_specified_study_folder}" ]; then
    StudyFolder="${command_line_specified_study_folder}"
fi

if [ -n "${command_line_specified_subj}" ]; then
    Subjlist="${command_line_specified_subj}"
fi

Subjlist=${Subjlist//@/ }
Subjlist=${Subjlist//$'\n'/ }
read -r -a Subjects <<< "$Subjlist"
NumSubjects=${#Subjects[@]}

read -r -a Tasks <<< "$TaskNameList"
######################################### FSF Files ##########################################
# FSF files define EVs, contrasts, and optional F-tests.
# Create Level 1 and 2 FSFs using FSL FEAT or edit suitable templates.
# Level 2 must combine the sessions below in the same order.
# Tokens: {StudyFolder}, {Subject}, {Task}, {Session}, {NumSubjects}
# Edit the patterns below with the tokens to match your folders and filenames.
# {Session} means one suffix, such as RL or LR, AP or PA, or numeric identifiers.
# To run multiple FSF designs for the same session, list in FsfDesignList their filename identifiers.
# For example, use the line below for these fsf filenames: tfMRI_EMOTION_RL_StudyDesignA_hp200_s4_level1.fsf tfMRI_EMOTION_RL_StudyDesignB_hp200_s4_level1.fsf
# FsfDesignList="StudyDesignA StudyDesignB".
# Use NONE for the default FSF filename without a design identifier.

# Example: tfMRI_EMOTION_RL_StudyDesignA_hp200_s4_level1.fsf or tfMRI_EMOTION_RL_hp200_s4_level1.fsf
FSFprocstring="hp200_s4"
FsfDesignList="NONE"

LevelOneFsfPattern="${HOME}/projects/HCPpipelines/Examples/fsf_templates/tfMRI_{Task}_{Session}{FsfDesign}_{FSFprocstring}_level1.fsf"

# Set an absolute path to CustomLevelTwoFsf to use your own Level 2 FSF.
# Use {Task} or {Subject} in the path to select different files per task or subject.
# Leave empty to use the standard per-subject FSF path.
# Example: CustomLevelTwoFsf="${HOME}/projects/CustomFSFs/tfMRI_{Task}_level2.fsf"
LevelTwoFsfMode="AUTOMATIC"
LevelTwoFsfTemplate="${HCPPIPEDIR}/Examples/fsf_templates/fsf_template_Level2.fsf"

# CUSTOM uses the task-specific pattern unless CustomLevelTwoFsf is set.
CustomLevelTwoFsf=""
LevelTwoFsfPattern="${HOME}/projects/HCPpipelines/Examples/fsf_templates/tfMRI_{Task}{FsfDesign}_{FSFprocstring}_level2.fsf"

# CUSTOM uses the task-specific pattern unless CustomLevelTwoFsf is set.
LevelOneTaskPattern="tfMRI_{Task}_{Session}"
LevelTwoTaskPattern="tfMRI_{Task}"
######################################### INPUTS ##########################################

# Requirements for this script
#  installed versions of: FSL, Connectome Workbench (wb_command)
#  environment: HCPPIPEDIR, FSLDIR 

FsfDesigns=("NONE")
if [[ -n "$FsfDesignList" ]]; then
    read -r -a FsfDesigns <<< "$FsfDesignList"
fi

case "${HippocampalOutput}" in
    YES) ;;
    NO) ;;
    *)
        echo "ERROR: --hippocampal-output must be YES or NO"
        exit 1
        ;;
esac

case "$LevelTwoFsfMode" in
    AUTOMATIC)
        LevelTwoFsfPattern="$LevelTwoFsfTemplate"
        if [[ ! -f "$LevelTwoFsfPattern" || ! -r "$LevelTwoFsfPattern" ]]; then
            echo "ERROR: Level 2 FSF template must be a readable file: $LevelTwoFsfPattern" >&2
            exit 1
        fi
        ;;
    CUSTOM)
        LevelTwoFsfPattern="${CustomLevelTwoFsf:-$LevelTwoFsfPattern}"
        ;;
    *)
        echo "ERROR: LevelTwoFsfMode must be AUTOMATIC or CUSTOM" >&2
        exit 1
        ;;
esac

# Log the originating call
echo "$@"

######################################### DO WORK ##########################################

for TaskName in "${Tasks[@]}"
do
    for FsfDesign in "${FsfDesigns[@]}"
    do
        for RegName in ${RegNames} ; do
            j=1
            for Parcellation in ${ParcellationList} ; do
                ParcellationFile=`echo "${ParcellationFileList}" | cut -d " " -f ${j}`

                for FinalSmoothingFWHM in $SmoothingList ; do
                    for Subject in "${Subjects[@]}"; do
                        echo "${Subject}"
                        prepare_fsf_file

                        if [[ "${command_line_specified_run_local}" == "TRUE" || "$QUEUE" == "" ]] ; then
                            echo "About to locally run ${HCPPIPEDIR}/TaskfMRIAnalysis/TaskfMRIAnalysis.sh"
                            queuing_command=("$HCPPIPEDIR"/global/scripts/captureoutput.sh)
                        else
                            echo "About to use fsl_sub to queue ${HCPPIPEDIR}/TaskfMRIAnalysis/TaskfMRIAnalysis.sh"
                            queuing_command=("${FSLDIR}/bin/fsl_sub" -q "$QUEUE")
                        fi

                        "${queuing_command[@]}" "$HCPPIPEDIR"/TaskfMRIAnalysis/TaskfMRIAnalysis.sh \
                            --study-folder="$StudyFolder" \
                            --subject="$Subject" \
                            --lvl1tasks="$LevelOneTasks" \
                            --lvl1fsfs="$LevelOneDesignNames" \
                            --lvl1fsf-files="$LevelOneFSFs" \
                            --lvl2task="$LevelTwoTask" \
                            --lvl2fsf="$LevelTwoDesignName" \
                            --lvl2fsf-file="$LevelTwoFSFs" \
                            --lowresmesh="$LowResMesh" \
                            --grayordinatesres="$GrayOrdinatesResolution" \
                            --origsmoothingFWHM="$OriginalSmoothingFWHM" \
                            --confound="$Confound" \
                            --finalsmoothingFWHM="$FinalSmoothingFWHM" \
                            --highpassfilter="$HighpassFilter" \
                            --vba="$VolumeBasedProcessing" \
                            --regname="$RegName" \
                            --procstring="$ProcSTRING" \
                            --parcellation="$Parcellation" \
                            --parcellationfile="$ParcellationFile" \
                            --hippocampal-output="$HippocampalOutput"
                    done
                done
                j=$((j + 1))
            done
        done
    done
done

echo "TaskfMRIAnalysisBatch complete"
