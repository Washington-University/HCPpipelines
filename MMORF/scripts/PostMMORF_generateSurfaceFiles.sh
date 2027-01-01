#!/bin/bash

#based substantially on PostFreeSurfer/scripts/FreeSurfer2CaretConvertAndRegisterNonlinear.sh

# --------------------------------------------------------------------------------
#  Usage Description Function
# --------------------------------------------------------------------------------
set -eu
script_name=$(basename "${0}")

show_usage() {
    cat <<EOF

${script_name}: Sub-script of MMORFPipeline.sh

EOF
}

# Allow script to return a Usage statement, before any other output or checking
if [ "$#" = "0" ]; then
    show_usage
    exit 1
fi


source "${HCPPIPEDIR}/global/scripts/debug.shlib" "$@"         # Debugging functions; also sources log.shlib
source ${HCPPIPEDIR}/global/scripts/opts.shlib                 # Command line option functions

opts_ShowVersionIfRequested $@

if opts_CheckForHelpRequest $@; then
    show_usage
    exit 0
fi

# ------------------------------------------------------------------------------
#  Verify required environment variables are set and log value
# ------------------------------------------------------------------------------

log_Check_Env_Var HCPPIPEDIR
log_Check_Env_Var FSLDIR
log_Check_Env_Var CARET7DIR

# ------------------------------------------------------------------------------
#  Gather and show positional parameters
# ------------------------------------------------------------------------------

log_Msg "START"

StudyFolder="$1"
log_Msg "StudyFolder: ${StudyFolder}"

Session="$2"
log_Msg "Session: ${Session}"

T1wFolder="$3"
log_Msg "T1wFolder: ${T1wFolder}"

AtlasSpaceFolder="$4"
log_Msg "AtlasSpaceFolder: ${AtlasSpaceFolder}"

NativeFolder="$5"
log_Msg "NativeFolder: ${NativeFolder}"


T1wImage="$6"
log_Msg "T1wImage: ${T1wImage}"

T2wImage="$7"
log_Msg "T2wImage: ${T2wImage}"



HighResMesh="${8}"
log_Msg "HighResMesh: ${HighResMesh}"

LowResMeshes="${9}"
log_Msg "LowResMeshes: ${LowResMeshes}"


AtlasTransform="${10}"
log_Msg "AtlasTransform: ${AtlasTransform}"

InverseAtlasTransform="${11}"
log_Msg "InverseAtlasTransform: ${InverseAtlasTransform}"

AtlasSpaceT1wImage="${12}"
log_Msg "AtlasSpaceT1wImage: ${AtlasSpaceT1wImage}"

AtlasSpaceT2wImage="${13}"
log_Msg "AtlasSpaceT2wImage: ${AtlasSpaceT2wImage}"


RegNames="${14}"
log_Msg "RegNames: ${RegNames}"

RegNameOrig="${15}"
log_Msg "RegNameOrig: ${RegNameOrig}"

InflateExtraScale="${16}"
log_Msg "InflateExtraScale: ${InflateExtraScale}"


MNINonLinearFolder="$StudyFolder"/"$Session"/"MNINonLinear"


LowResMeshes=${LowResMeshes//@/ }
log_Msg "LowResMeshes: ${LowResMeshes}"

RegNames=${RegNames//@/ }
log_Msg "RegNames: ${RegNames}"


if [ ! -e "$AtlasSpaceFolder"/"$NativeFolder" ] ; then
    mkdir "$AtlasSpaceFolder"/"$NativeFolder"
fi

for LowResMesh in ${LowResMeshes} ; do
    if [ ! -e "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k ] ; then
        mkdir "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k
    fi
done

if [ ! -e "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k ] ; then
    mkdir "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k
fi

if [ ! -e "$AtlasSpaceFolder"/ROIs ] ; then
    mkdir -p "$AtlasSpaceFolder"/ROIs
fi

if [ ! -e "$AtlasSpaceFolder"/Results ] ; then
    mkdir "$AtlasSpaceFolder"/Results
fi

LabelStems=(
    aparc.a2009s
    aparc
)

ScalarStems=(
    corrThickness
    curvature
    MyelinMap_BC
    SmoothedMyelinMap_BC
    sulc
    thickness
    MRcorrThickness
)

# -----------------------------
# Helper: process a mesh folder (dlabel + dscalar + optional Myelin)
# -----------------------------
process_mesh_folder() {
    local MeshFolder="$1"
    local Prefix="$2"
    local RegName="$3"
    local IncludeMyelin="$4"  # "yes" or "no"
    local Mesh="$5"           # e.g., "32k", "59k"
    local Spec
    local File
    local Path
    Spec="${AtlasSpaceFolder}/${MeshFolder}/${Session}${RegString}${Prefix}.wb.spec"

    # --- dlabel files ---
    for Stem in "${LabelStems[@]}"; do
        File="${Session}.${Stem}${RegString1}${Prefix}.dlabel.nii"
        Path="${MNINonLinearFolder}/${MeshFolder}/${File}"
        if [[ "$MeshFolder" == "fsaverage_LR${HighResMesh}k" ]]; then
            Path="${MNINonLinearFolder}/${File}"
        fi
        add_to_spec "$Spec" "$Path"
    done

    # --- dscalar files ---
    for Stem in "${ScalarStems[@]}"; do
        File="${Session}.${Stem}${RegString1}${Prefix}.dscalar.nii"
        Path="${MNINonLinearFolder}/${MeshFolder}/${File}"
        if [[ "$MeshFolder" == "fsaverage_LR${HighResMesh}k" ]]; then
            Path="${MNINonLinearFolder}/${File}"
        fi
        add_to_spec "$Spec" "$Path"
    done


    Spec="${AtlasSpaceFolder}/${MeshFolder}/${Session}${Prefix}.wb.spec"

    # --- Myelin maps for native only ---
    if [[ "$IncludeMyelin" == "yes" ]]; then
        for Map in "MyelinMap_BC${RegString1}" "SmoothedMyelinMap_BC${RegString1}"; do
            File="${Session}.${Map}${Prefix}.dscalar.nii"
            Path="${MNINonLinearFolder}/${MeshFolder}/${File}"
            add_to_spec "$Spec" "$Path"
        done
    fi
}

for RegName in ${RegNames} ; do
    if [ "${RegName}" == "MSMSulc" | "${RegName}" == "NONE" ]; then
        RegString=""
        RegString1=""
        RegString2="_MSMSulc"
        RegName="MSMSulc"
    else
        RegString=".${RegName}"
        RegString1="_${RegName}"
        RegString2="_${RegName}"
    fi

    if [ "${T2wImage}" != "NONE" ]; then
        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/"$NativeFolder"/"$Session".native.wb.spec INVALID "$AtlasSpaceFolder"/"$AtlasSpaceT2wImage".nii.gz
    fi
    ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/"$NativeFolder"/"$Session".native.wb.spec INVALID "$AtlasSpaceFolder"/"$AtlasSpaceT1wImage".nii.gz

    if [ "${T2wImage}" != "NONE" ]; then
        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec INVALID "$AtlasSpaceFolder"/"$AtlasSpaceT2wImage".nii.gz
    fi
    ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec INVALID "$AtlasSpaceFolder"/"$AtlasSpaceT1wImage".nii.gz


    for LowResMesh in ${LowResMeshes} ; do
        if [ "${T2wImage}" != "NONE" ]; then
            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec INVALID "$AtlasSpaceFolder"/"$AtlasSpaceT2wImage".nii.gz
        fi
        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec INVALID "$AtlasSpaceFolder"/"$AtlasSpaceT1wImage".nii.gz

    done



    # -----------------------------
    # Function: add a file to a spec
    # -----------------------------
    add_to_spec() {
        local Spec="$1"
        local Path="$2"

        [[ -f "$Path" ]] || echo "Warning: file not found $Path"
        ${CARET7DIR}/wb_command -add-to-spec-file "$Spec" INVALID "$Path"
    }

    #Loop through left and right hemispheres
    for Hemisphere in L R ; do
        #Set a bunch of different ways of saying left and right
        if [ $Hemisphere = "L" ] ; then
            hemisphere="l"
            Structure="CORTEX_LEFT"
        elif [ $Hemisphere = "R" ] ; then
            hemisphere="r"
            Structure="CORTEX_RIGHT"
        fi

        #native Mesh Processing
        #Convert and volumetrically register white and pial surfaces makign linear and nonlinear copies, add each to the appropriate spec file
        Types="ANATOMICAL@GRAY_WHITE ANATOMICAL@PIAL"
        i=1
        for Surface in white pial ; do
            Type=$(echo "$Types" | cut -d " " -f $i)
            Secondary=$(echo "$Type" | cut -d "@" -f 2)
            Type=$(echo "$Type" | cut -d "@" -f 1)
            if [ ! $Secondary = $Type ] ; then
                Secondary=$(echo " -surface-secondary-type ""$Secondary")
            else
                Secondary=""
            fi


            ${CARET7DIR}/wb_command -surface-apply-warpfield "$T1wFolder"/"$NativeFolder"/"$Session"."$Hemisphere"."$Surface".native.surf.gii "$InverseAtlasTransform".nii.gz "$AtlasSpaceFolder"/"$NativeFolder"/"$Session"."$Hemisphere"."$Surface".native.surf.gii -fnirt "$AtlasTransform".nii.gz
            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/"$NativeFolder"/"$Session".native.wb.spec $Structure "$AtlasSpaceFolder"/"$NativeFolder"/"$Session"."$Hemisphere"."$Surface".native.surf.gii
            i=$(( i+1 ))
        done

            #Create midthickness by averaging white and pial surfaces and use it to make inflated surfacess
        for Folder in "$AtlasSpaceFolder" ; do
            ${CARET7DIR}/wb_command -surface-average "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".midthickness.native.surf.gii -surf "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".white.native.surf.gii -surf "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".pial.native.surf.gii
            ${CARET7DIR}/wb_command -set-structure "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".midthickness.native.surf.gii ${Structure} -surface-type ANATOMICAL -surface-secondary-type MIDTHICKNESS
            ${CARET7DIR}/wb_command -add-to-spec-file "$Folder"/"$NativeFolder"/"$Session".native.wb.spec $Structure "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".midthickness.native.surf.gii

            #get number of vertices from native file
            NativeVerts=$(${CARET7DIR}/wb_command -file-information "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".midthickness.native.surf.gii | grep 'Number of Vertices:' | cut -f2 -d: | tr -d '[:space:]')

            #HCP fsaverage_LR32k used -iterations-scale 0.75. Compute new param value for native mesh density
            NativeInflationScale=$(echo "scale=4; $InflateExtraScale * 0.75 * $NativeVerts / 32492" | bc -l)

            ${CARET7DIR}/wb_command -surface-generate-inflated "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".midthickness.native.surf.gii "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".inflated.native.surf.gii "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".very_inflated.native.surf.gii -iterations-scale $NativeInflationScale
            ${CARET7DIR}/wb_command -add-to-spec-file "$Folder"/"$NativeFolder"/"$Session".native.wb.spec $Structure "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".inflated.native.surf.gii
            ${CARET7DIR}/wb_command -add-to-spec-file "$Folder"/"$NativeFolder"/"$Session".native.wb.spec $Structure "$Folder"/"$NativeFolder"/"$Session"."$Hemisphere".very_inflated.native.surf.gii
        done

        if [ "${RegName}" == "MSMSulc" | "${RegName}" == "NONE" ]; then
            CurrentSphere="${MNINonLinearFolder}/${NativeFolder}/${Session}.${Hemisphere}.sphere.MSMSulc.native.surf.gii"

        else
            CurrentSphere="${MNINonLinearFolder}/${NativeFolder}/${Session}.${Hemisphere}.sphere.${RegName}.native.surf.gii"
        fi


        NewSphere="${HCPPIPEDIR}/global/templates/standard_mesh_atlases/${Hemisphere}.sphere.${HighResMesh}k_fs_LR.surf.gii"

        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec" $Structure "${MNINonLinearFolder}/${Session}.${Hemisphere}.sphere."$HighResMesh"k_fs_LR.surf.gii"
        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec" $Structure "${MNINonLinearFolder}/${Session}.${Hemisphere}.flat."$HighResMesh"k_fs_LR.surf.gii"



        #Populate Highres fs_LR spec file.  Deform surfaces and other data according to native to folding-based registration selected above.  Regenerate inflated surfaces.
        for Surface in white midthickness pial ; do
            ${CARET7DIR}/wb_command -surface-resample "$AtlasSpaceFolder"/"$NativeFolder"/"$Session"."$Hemisphere"."$Surface".native.surf.gii ${CurrentSphere} ${NewSphere} BARYCENTRIC "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere"."$Surface"${RegString1}."$HighResMesh"k_fs_LR.surf.gii
            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec $Structure "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere"."$Surface"${RegString1}."$HighResMesh"k_fs_LR.surf.gii
        done

        #HCP fsaverage_LR32k used -iterations-scale 0.75. Compute new param value for high res mesh density
        HighResInflationScale=$(echo "scale=4; $InflateExtraScale * 0.75 * $HighResMesh / 32" | bc -l)

        ${CARET7DIR}/wb_command -surface-generate-inflated "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere".midthickness${RegString1}."$HighResMesh"k_fs_LR.surf.gii "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere".inflated${RegString1}."$HighResMesh"k_fs_LR.surf.gii "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere".very_inflated${RegString1}."$HighResMesh"k_fs_LR.surf.gii -iterations-scale $HighResInflationScale
        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec $Structure "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere".inflated${RegString1}."$HighResMesh"k_fs_LR.surf.gii
        ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"${RegString}."$HighResMesh"k_fs_LR.wb.spec $Structure "$AtlasSpaceFolder"/fsaverage_LR"$HighResMesh"k/"$Session"."$Hemisphere".very_inflated${RegString1}."$HighResMesh"k_fs_LR.surf.gii

        for LowResMesh in ${LowResMeshes} ; do
            #Create downsampled fs_LR spec file in structural space.
            LowResMeshTemp="${LowResMesh}k"
            
            NewSphere="${HCPPIPEDIR}/global/templates/standard_mesh_atlases/${Hemisphere}.sphere.${LowResMeshTemp}_fs_LR.surf.gii"

            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec" $Structure "${MNINonLinearFolder}/fsaverage_LR"$LowResMesh"k/${Session}.${Hemisphere}.sphere."$LowResMesh"k_fs_LR.surf.gii"
            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec" $Structure "${MNINonLinearFolder}/fsaverage_LR"$LowResMesh"k/${Session}.${Hemisphere}.flat."$LowResMesh"k_fs_LR.surf.gii"


            for Surface in white midthickness pial ; do
                ${CARET7DIR}/wb_command -surface-resample "$AtlasSpaceFolder"/"$NativeFolder"/"$Session"."$Hemisphere"."$Surface".native.surf.gii ${CurrentSphere} ${NewSphere} BARYCENTRIC "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere"."$Surface"${RegString1}."$LowResMesh"k_fs_LR.surf.gii
                ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec $Structure "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere"."$Surface"${RegString1}."$LowResMesh"k_fs_LR.surf.gii
            done

            #HCP fsaverage_LR32k used -iterations-scale 0.75. Recalculate in case using a different mesh
            LowResInflationScale=$(echo "scale=4; $InflateExtraScale * 0.75 * $LowResMesh / 32" | bc -l)

            ${CARET7DIR}/wb_command -surface-generate-inflated "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere".midthickness${RegString1}."$LowResMesh"k_fs_LR.surf.gii "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere".inflated${RegString1}."$LowResMesh"k_fs_LR.surf.gii "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere".very_inflated${RegString1}."$LowResMesh"k_fs_LR.surf.gii -iterations-scale $LowResInflationScale
            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec $Structure "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere".inflated${RegString1}."$LowResMesh"k_fs_LR.surf.gii
            ${CARET7DIR}/wb_command -add-to-spec-file "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"${RegString}."$LowResMesh"k_fs_LR.wb.spec $Structure "$AtlasSpaceFolder"/fsaverage_LR"$LowResMesh"k/"$Session"."$Hemisphere".very_inflated${RegString1}."$LowResMesh"k_fs_LR.surf.gii
            
        done
    done


    process_mesh_folder "$NativeFolder" ".native" "$RegName" "yes" "native"

    MeshFolder="fsaverage_LR${HighResMesh}k"
    Mesh="${HighResMesh}k"
    process_mesh_folder "$MeshFolder" ".${Mesh}_fs_LR" "$RegName" "no" "$Mesh"

    for LowResMesh in ${LowResMeshes}; do
        MeshFolder="fsaverage_LR${LowResMesh}k"
        Mesh="${LowResMesh}k"
        process_mesh_folder "$MeshFolder" ".${Mesh}_fs_LR" "$RegName" "no" "$Mesh"
    done

    done

log_Msg "END"

