###############################################################################
# Quartus Prime Lite 18.1 CLI Build Script for Avalon-MM Color Correction IP
# Target Board: Terasic DE10-Standard (Cyclone V 5CSXFC6D6F31C6)
###############################################################################

load_package flow

set project_name "color_correction_avalon"

if {[project_exists $project_name]} {
    project_open -revision $project_name $project_name
} else {
    project_new -revision $project_name $project_name
}

set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name DEVICE 5CSXFC6D6F31C6
set_global_assignment -name TOP_LEVEL_ENTITY color_correction_avalon
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files_avalon

set_global_assignment -name VERILOG_FILE ../src/color_correction_core.v
set_global_assignment -name VERILOG_FILE ../src/color_correction_avalon.v
set_global_assignment -name SDC_FILE color_correction_core.sdc

set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"
set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL

export_assignments

execute_flow -compile

project_close
