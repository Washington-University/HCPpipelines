#!/bin/bash
set -eu

pipedirguessed=0
if [[ "${HCPPIPEDIR:-}" == "" ]]
then
    pipedirguessed=1
    #fix this if the script is more than one level below HCPPIPEDIR
    export HCPPIPEDIR="$(dirname -- "$0")/.."
fi

# Load function libraries
source "${HCPPIPEDIR}/global/scripts/debug.shlib" "$@"    # Debugging functions; also sources log.shlib
source "${HCPPIPEDIR}/global/scripts/newopts.shlib" "$@"  # Command line option functions


# Perform the steps of the HCP Diffusion Preprocessing Pipeline
opts_SetScriptDescription "Prepare the data to run Tractography"

opts_AddMandatory '--path' 'StudyFolder' 'Path' "path to session's data folder"
opts_AddMandatory '--subject' 'Subject' 'subject ID' ""
opts_AddMandatory '--volume-space' 'volspace' 'string' "which volume space to generate the tractography outputs in, must be T1w, or MMORFNonLinear"
opts_AddMandatory '--diffresmesh' 'DiffResMesh' 'number' 'diffusion res mesh number'
opts_AddMandatory '--bpxdir' 'BedpostXFolder' 'folder that stores bedpostX results or whim results' 'BEDPOSTX volspace or whim folder'
opts_AddMandatory '--seeding-strategy' 'SeedingStrategy' 'Matrix3 or Matrix1' 'whether to seed tractography from the gray/white boundary (Matrix1) or from all of white matter (Matrix3)'
opts_AddMandatory '--group' 'whim' 'TRUE or FALSE' "Whether WHIM options were used in the Pre- and Tractography pipelines for this volume space"
opts_AddOptional '--cleanup' 'cleanup' 'TRUE or FALSE' "indicate if you want to cleanup the intermediate files. Default is FALSE" "FALSE"


opts_ParseArguments "$@"

whim=$(opts_StringToBool "$whim") 
cleanup=$(opts_StringToBool "$cleanup")


if [[ "$volspace" != "T1w" && "$volspace" != "MMORFNonLinear" ]]; then
    log_Err_Abort "--volume-space must be T1w or MMORFNonLinear"
fi

if [[ "$volspace" == "T1w" ]] && ((whim)); then
    log_Err_Abort "--whimmask cannot be used when --volume-space is T1w, because rigid alignment is not sufficient for a meaningful human cross-subject white matter space"
fi

if [[ "$volspace" == "MMORFNonLinear" ]] && ((whim)); then
    log_Err_Abort "--whimmask must be provided when --volume-space is MMORFNonLinear, so that WHIM can allow combining data across subjects"
fi


if ((pipedirguessed))
then
    log_Err_Abort "HCPPIPEDIR is not set, you must first source your edited copy of Examples/Scripts/SetUpHCPPipeline.sh"
fi

opts_ShowValues

"$HCPPIPEDIR"/show_version

# ------------------------------------------------------------------------------
#  Verify required environment variables are set and log value
# ------------------------------------------------------------------------------

log_Check_Env_Var HCPPIPEDIR
log_Check_Env_Var FSLDIR
log_Check_Env_Var CARET7DIR

log_Msg "Platform Information Follows: "
uname -a

TrajectorySpaceFolder="${StudyFolder}/${Subject}/${volspace}"
T1wDiffusionFolder="${StudyFolder}/${Subject}/T1w/Diffusion"
DiffusionResolution=`${FSLDIR}/bin/fslval ${T1wDiffusionFolder}/data pixdim1`
DiffusionResolution=`printf "%0.2f" ${DiffusionResolution}`
ResultsFolder="${TrajectorySpaceFolder}/Results"
DiffMeshFolder="${TrajectorySpaceFolder}/fsaverage_LR${DiffResMesh}k"
TractographyResultsFolder="${ResultsFolder}/Matrix${Matrix}WholeBrainTractography"
BedpostXFolderPath="${TrajectorySpaceFolder}/${BedpostXFolder}" 
BedpostXFolderPathT1w="${StudyFolder}/${Subject}/T1w/${BedpostXFolder}" 

log_Msg "Converting Probtrackx Matrices"
if ((whim)); then
  GreyDScalar="${DiffMeshFolder}/Grey_whim.dscalar.nii"
else
  GreyDScalar="${DiffMeshFolder}/Grey.dscalar.nii"
fi

case "$SeedingStrategy" in
    Matrix3)
        ${CARET7DIR}/wb_command -probtrackx-dot-convert ${TractographyResultsFolder}/fdt_matrix3.dot WBSPARSE ${TractographyResultsFolder}/fdt_matrix3.dconn.wbsparse -row-cifti ${GreyDScalar} -col-cifti ${GreyDScalar} COLUMN -transpose -make-symmetric
        ${CARET7DIR}/wb_command -probtrackx-dot-convert ${TractographyResultsFolder}/fdt_matrix3_lengths.dot WBSPARSE ${TractographyResultsFolder}/fdt_matrix3_lengths.dconn.wbsparse -row-cifti ${GreyDScalar} COLUMN -col-cifti ${GreyDScalar} COLUMN -transpose -make-symmetric
        ;;
    Matrix1)
        ${CARET7DIR}/wb_command -probtrackx-dot-convert ${TractographyResultsFolder}/fdt_matrix1.dot WBSPARSE ${TractographyResultsFolder}/fdt_matrix1.dconn.wbsparse -row-cifti ${GreyDScalar} -col-cifti ${GreyDScalar} COLUMN -transpose
        ${CARET7DIR}/wb_command -probtrackx-dot-convert ${TractographyResultsFolder}/fdt_matrix1_lengths.dot WBSPARSE ${TractographyResultsFolder}/fdt_matrix1_lengths.dconn.wbsparse -row-cifti ${GreyDScalar} COLUMN -col-cifti ${GreyDScalar} COLUMN -transpose
        ;;
    *)
        echo "ERROR: Invalid SeedingStrategy '$SeedingStrategy'. Expected 'Matrix1' or 'Matrix3'." >&2
        exit 1
        ;;
esac

if ((whim)); then
  ${CARET7DIR}/wb_command -convert-matrix4-to-workbench-sparse ${TractographyResultsFolder}/fdt_matrix4_1.mtx ${TractographyResultsFolder}/fdt_matrix4_2.mtx ${TractographyResultsFolder}/fdt_matrix4_3.mtx ${BedpostXFolderPath}/${BedpostXFolder}_Whole_Brain_Trajectory_1.25.fiberTEMP.nii ${TractographyResultsFolder}/tract_space_coords_for_fdt_matrix4 ${TractographyResultsFolder}/fdt_matrix4.trajTEMP.wbsparse -cifti-seeds ${GreyDScalar} COLUMN
else
  ${CARET7DIR}/wb_command -convert-matrix4-to-workbench-sparse ${TractographyResultsFolder}/fdt_matrix4_1.mtx ${TractographyResultsFolder}/fdt_matrix4_2.mtx ${TractographyResultsFolder}/fdt_matrix4_3.mtx ${BedpostXFolderPathT1w}/Diffusion.bedpostX_Whole_Brain_Trajectory_1.25.fiberTEMP.nii ${TractographyResultsFolder}/tract_space_coords_for_fdt_matrix4 ${TractographyResultsFolder}/fdt_matrix4.trajTEMP.wbsparse -cifti-seeds ${GreyDScalar} COLUMN
fi

if ((cleanup)); then
  rm -f ${TractographyResultsFolder}/fdt_matrix4_1.mtx
  rm -f ${TractographyResultsFolder}/fdt_matrix4_2.mtx
  rm -f ${TractographyResultsFolder}/fdt_matrix4_3.mtx
  case "$SeedingStrategy" in
    Matrix3)
        rm -f ${TractographyResultsFolder}/fdt_matrix3.dot
        rm -f ${TractographyResultsFolder}/fdt_matrix3_lengths.dot
        ;;
    Matrix1)
        rm -f ${TractographyResultsFolder}/fdt_matrix1.dot
        rm -f ${TractographyResultsFolder}/fdt_matrix1_lengths.dot
        ;;
    *)
        echo "ERROR: Invalid SeedingStrategy '$SeedingStrategy'. Expected 'Matrix1' or 'Matrix3'." >&2
        exit 1
        ;;
  esac
fi


log_Msg "Completed"

