###############################################################################
# Quartus Prime Lite 18.1 CLI Build Script for Color Correction IP Core
# Target Board: Terasic DE10-Standard (Cyclone V 5CSXFC6D6F31C6)
# Usage:
#   D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_quartus.tcl
###############################################################################

load_package flow

set project_name "color_correction_core"

if {[project_exists $project_name]} {
    project_open -revision $project_name $project_name
} else {
    project_new -revision $project_name $project_name
}

# Target FPGA: Cyclone V (DE10-Standard)
set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name DEVICE 5CSXFC6D6F31C6
set_global_assignment -name TOP_LEVEL_ENTITY color_correction_core
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files

# Source RTL & Timing Constraints
set_global_assignment -name VERILOG_FILE ../src/color_correction_core.v
set_global_assignment -name SDC_FILE color_correction_core.sdc

# Optimization mode: Balanced / High Performance
set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"
set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL

export_assignments

# Run full FPGA flow: Analysis & Synthesis -> Fitter -> Assembler -> Timing Analyzer
execute_flow -compile

project_close
