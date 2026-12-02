# ModelSim script for the sound synthesizer (bomb_sounds.v).
# Usage (in the ModelSim transcript):   cd <this ModelSimAudio folder>
#                                       do testbench.tcl
# Only bomb_sounds.v + testbench.v are needed (no Altera libraries).
# The run takes a few minutes (it makes ~30 s of 48 kHz sound).
# When it ends, bomb_sounds.wav appears in this folder - open it in any audio player.

set DESIGN_DIR ..

if {![file exists $DESIGN_DIR/bomb_sounds.v]} {
    puts "ERROR: $DESIGN_DIR/bomb_sounds.v not found - run this from the ModelSimAudio folder"
    return
}

if {[file exists work]} {
    vdel -lib work -all
}
vlib work
vmap work work

vlog -work work $DESIGN_DIR/bomb_sounds.v
vlog -work work testbench.v

vsim -t 1ns -voptargs=+acc work.testbench

do wave.do
run -all
wave zoom full
