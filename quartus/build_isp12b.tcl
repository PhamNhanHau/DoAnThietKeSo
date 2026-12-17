###############################################################################
# Quartus Prime Lite 18.1 CLI Build Script for 12-bit Linear-Light Mini-ISP +
# Robust Hardware AWB (isp_awb_pipeline_12b)
# Target Board: Terasic DE10-Standard (Cyclone V 5CSXFC6D6F31C6)
###############################################################################

load_package flow

set project_name "isp_awb_pipeline_12b"

if {[project_exists $project_name]} {
    project_open -revision $project_name $project_name
} else {
    project_new -revision $project_name $project_name
}

set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name DEVICE 5CSXFC6D6F31C6
set_global_assignment -name TOP_LEVEL_ENTITY isp_awb_pipeline_12b
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files_isp12b

set_global_assignment -name VERILOG_FILE ../src/lut_srgb_degamma_12b.v
set_global_assignment -name VERILOG_FILE ../src/lut_srgb_gamma_12b.v
set_global_assignment -name VERILOG_FILE ../src/color_correction_core_12b.v
set_global_assignment -name VERILOG_FILE ../src/awb_robust_gray_world.v
set_global_assignment -name VERILOG_FILE ../src/isp_awb_pipeline_12b.v
set_global_assignment -name SDC_FILE color_correction_core.sdc

set_parameter -name GAMMA_LUT_FILE "../src/lut_srgb_gamma_12b.hex"

set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"
set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL

export_assignments

execute_flow -compile

project_close
