# NEXTGX4000 Vivado build (non-project mode)
#
#   Vivado Tcl Shell:   cd C:/RetroPortLab/NextCores/NEXTGX4000/nextgx4000/vivado
#                       source build.tcl
#   Command Prompt:     vivado -mode batch -source build.tcl
#
# Output: build/nextgx4000.bit.  The menu firmware comes ready-built
# (fw/hex/fw_?.hex); a newer fw/build/fw_?.hex from your own build is used
# instead.
#
# The version: VERSION (one line, e.g. 0.1) is the only place it is kept.
# From it: the .bit's UserID (corever 1.1: 0.1 -> 0x00010000, decimal digit
# pairs), core.cfg's name, and the firmware's VERSION (checked here).

set start_dir [pwd]
catch {close_design -quiet}
catch {close_project -quiet}
set part xc7a35tcsg324-2
set root [file normalize [file dirname [info script]]/..]
set out  [file normalize [file dirname [info script]]/build]
set name nextgx4000
puts "NEXTGX4000: Amstrad GX4000 build"
file mkdir $out

# ---- the version
set fh [open $root/VERSION r]; set ver [string trim [read $fh]]; close $fh
set groups [split $ver .]
set userid ""
for {set i 0} {$i < 4} {incr i} {
	set g [lindex $groups $i]
	if {$g eq ""} { set g 0 }
	if {$g > 99} { error "VERSION $ver: each part must be 0-99" }
	append userid [format %02d $g]
}
puts "version $ver: UserID 0x$userid"
set fh [open $root/fw/main.c r]; set fwsrc [read $fh]; close $fh
if {![regexp {#define VERSION "NEXTGX4000 ([0-9.]+)"} $fwsrc -> fwver] || $fwver ne $ver} {
	error "fw/main.c's VERSION is not NEXTGX4000 $ver: rebuild the firmware (fw/tools/build_fw.ps1)"
}
set cfgfile $root/sdcard/machines/gx4000/core.cfg
set fh [open $cfgfile r]; fconfigure $fh -translation binary; set cfgtxt [read $fh]; close $fh
regsub -line {^name=[^\r\n]*} $cfgtxt "name=GX4000 $ver" newtxt
if {$newtxt ne $cfgtxt} {
	set fh [open $cfgfile w]; fconfigure $fh -translation binary; puts -nonewline $fh $newtxt; close $fh
}

# ---- sources: MiSTer's Amstrad CPC parts (rtl/: GPL) and NEXTGX4000's ASIC
set rtl $root/rtl
read_vhdl [list $rtl/T80/T80_Pack.vhd $rtl/T80/T80_ALU.vhd $rtl/T80/T80_MCode.vhd $rtl/T80/T80_Reg.vhd $rtl/T80/T80.vhd $rtl/T80/T80pa.vhd]
read_verilog -sv [list \
	$rtl/GA40010/rslatch.v $rtl/GA40010/casgen_sync.v $rtl/GA40010/syncgen_sync.v $rtl/GA40010/video.sv $rtl/GA40010/ga40010.sv \
	$rtl/UM6845R.v $rtl/YM2149.sv $rtl/i8255.v $rtl/crt_filter.v $rtl/lightgun.sv \
	$rtl/gx_asic.sv $rtl/cpc_keys.sv $rtl/gx4000.sv ]
# ---- the Next side
read_verilog [list \
	$root/next/gx4000next_top.v \
	$root/next/gx4000next_core.v \
	$root/next/clocks_gx.v \
	$root/next/video_gx.v \
	$root/next/next_io.v \
	$root/next/host_soc.v \
	$root/next/picorv32.v \
	$root/next/osd.v ]
read_verilog -sv [glob $root/next/hdmi/*.sv]
# the firmware: 14 block RAMs of 1K words, fw_a.hex ... (the newer of a
# local fw/build and the committed fw/hex copy)
set fwdir $root/fw/hex
if {[file exists $root/fw/build/fw_a.hex] && [file mtime $root/fw/build/fw_a.hex] > [file mtime $fwdir/fw_a.hex]} {
	set fwdir $root/fw/build
}
puts "firmware: $fwdir/fw_*.hex"
set mems [list]
foreach f [glob $fwdir/fw_?.hex] { file copy -force $f $out/; lappend mems $out/[file tail $f] }
read_mem $mems

read_xdc $root/vivado/nextgx4000_ks3.xdc

cd $out

# ---- synthesis
synth_design -top gx4000next_top -part $part -flatten_hierarchy rebuilt -directive Default -include_dirs [list $rtl]
write_checkpoint -force $out/post_synth.dcp
report_utilization -file $out/utilization_synth.rpt
report_utilization -hierarchical -hierarchical_depth 4 -file $out/utilization_synth_hier.rpt

# ---- implementation
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $out/post_route.dcp
report_utilization    -file $out/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 4 -file $out/utilization_hier.rpt
report_timing_summary -file $out/timing.rpt -max_paths 20
report_drc            -file $out/drc.rpt

set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
puts "NEXTGX4000: worst setup slack $wns ns"
if {$wns < 0} { puts "WARNING: timing not met, see build/timing.rpt" }

# ---- bitstream (the version in the UserID: corever 1.1)
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.USERID 0x$userid [current_design]
write_bitstream -force $out/$name.bit
puts "NEXTGX4000: wrote $out/$name.bit (version $ver)"
close_design -quiet

cd $start_dir
