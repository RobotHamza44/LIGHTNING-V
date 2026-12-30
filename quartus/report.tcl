# report.tcl - save the timing results of a compiled revision.
#   quartus_sta -t report.tcl speed
# Writes reports/speed-timing.txt (Fmax and the slowest paths, step by step).

set revision [lindex $quartus(args) 0]
file mkdir reports
set out "reports/$revision-timing.txt"
file delete $out

project_open riscv -revision $revision
create_timing_netlist
read_sdc
update_timing_netlist

# Every operating condition: hot and cold, slow and fast chips
foreach_in_collection condition [get_available_operating_conditions] {
    set_operating_conditions $condition
    update_timing_netlist
    set f [open $out a]
    puts $f "==== [get_operating_conditions_info $condition -display_name] ===="
    close $f
    report_clock_fmax_summary -append -file $out
    report_timing -setup -npaths 1 -detail summary -append -file $out
    report_timing -hold -npaths 1 -detail summary -append -file $out
}

# The slowest paths in detail, at the slowest condition (hot, slow chip)
set_operating_conditions -model slow -temperature 85 -voltage 1100
update_timing_netlist
report_timing -setup -npaths 3 -detail full_path -append -file $out

# The slowest path of each kind, to see what limits the speed next. Data memory
# reads on the falling edge, so some paths have only half a cycle.
foreach {name from to} {
    "First half: rising to falling edge"  rise fall
    "Second half: falling to rising edge" fall rise
    "Whole cycle: rising to rising edge"  rise rise
} {
    set f [open $out a]
    puts $f "==== $name ===="
    close $f
    report_timing -setup -npaths 1 -detail path_only \
        -${from}_from_clock clk -${to}_to_clock clk -append -file $out
}

delete_timing_netlist
project_close
