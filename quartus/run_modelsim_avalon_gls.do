# =============================================================================
# ModelSim-Altera 10.5b Post-Fit Gate-Level Simulation: color_correction_avalon
# Run from DoAnMonHoc/:
#   D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_avalon_gls.do
# =============================================================================

onbreak {resume}

if {[file exists quartus/simulation/modelsim/work_gls_avalon]} {
    vdel -lib quartus/simulation/modelsim/work_gls_avalon -all
}
vlib quartus/simulation/modelsim/work_gls_avalon
vmap work quartus/simulation/modelsim/work_gls_avalon

vlog -work work quartus/simulation/modelsim/color_correction_avalon.vo
vlog -work work tb/color_correction_avalon_tb.v

vsim -t 1ps -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver -L altera_lnsim_ver -L cyclonev_ver -L cyclonev_hssi_ver -L cyclonev_pcie_hip_ver work.color_correction_avalon_tb
run -all
quit -f
