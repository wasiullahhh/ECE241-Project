onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate -divider {inputs (pulses)}
add wave -noupdate /testbench/ce
add wave -noupdate /testbench/tick_p
add wave -noupdate /testbench/solved_p
add wave -noupdate /testbench/win_p
add wave -noupdate /testbench/lose_p
add wave -noupdate -divider {sound out}
add wave -noupdate -format Analog-Step -height 80 -max 32767 -min -32768 -radix decimal /testbench/sample
add wave -noupdate -divider {inside}
add wave -noupdate /testbench/U1/tk_on
add wave -noupdate /testbench/U1/mu_mode
add wave -noupdate /testbench/U1/ex_on
configure wave -namecolwidth 150
configure wave -valuecolwidth 80
update
