# =============================================================================
# ModelSim-Altera 10.5b Post-Fit Gate-Level Simulation: color_correction_core
# Run from DoAnMonHoc/:
#   D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_gls.do
# =============================================================================

onbreak {resume}

if {[file exists quartus/simulation/modelsim/work_gls]} {
    vdel -lib quartus/simulation/modelsim/work_gls -all
}
vlib quartus/simulation/modelsim/work_gls
vmap work quartus/simulation/modelsim/work_gls

vlog -work work quartus/simulation/modelsim/color_correction_core.vo
vlog -work work tb/color_correction_core_tb.v

vsim -t 1ps -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver -L altera_lnsim_ver -L cyclonev_ver -L cyclonev_hssi_ver -L cyclonev_pcie_hip_ver work.color_correction_core_tb
run -all
quit -f
