# de1_soc.sdc - the clocks on the DE1-SoC board
create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
create_generated_clock -name clk -source [get_ports CLOCK_50] -divide_by 2 [get_registers clk]
create_generated_clock -name VGA_CLK -source [get_registers clk] -invert [get_ports VGA_CLK]
derive_clock_uncertainty

# The video chip (ADV7123) needs its inputs 0.2 ns before the clock edge and
# 1.5 ns after it
set video [get_ports {VGA_R[*] VGA_G[*] VGA_B[*] VGA_BLANK_N}]
set_output_delay -clock VGA_CLK -max 0.2 $video
set_output_delay -clock VGA_CLK -min -1.5 $video

# People and LEDs are slow, and the design does not depend on when these arrive
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to [get_ports {LEDR[*] VGA_HS VGA_VS VGA_SYNC_N}]
