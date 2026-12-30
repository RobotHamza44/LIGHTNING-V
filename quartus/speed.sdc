# speed.sdc - the clock speed Quartus should aim for
# Deliberately faster than the design can manage, so that Quartus keeps
# trying. The timing report then shows the highest speed it reached (Fmax).
create_clock -name clk -period 16.000 [get_ports clk]
derive_clock_uncertainty
