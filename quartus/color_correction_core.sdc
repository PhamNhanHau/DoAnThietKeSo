# =============================================================================
# Timing Constraints (SDC) for Color Correction IP Core
# Target: Full HD 1080p @ 60fps -> Pixel Clock = 148.5 MHz (T = 6.734 ns)
# =============================================================================

create_clock -name clk -period 6.734 [get_ports {clk}]

derive_pll_clocks
derive_clock_uncertainty

# Asynchronous active-low reset false path
set_false_path -from [get_ports {rst_n}]
