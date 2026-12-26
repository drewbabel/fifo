#   make MOD=sync_fifo           		    compile rtl/ + that tb, run; a test FAIL exits nonzero
#   make wave MOD=sync_fifo        			same, then open the waveform in surfer (opens even on FAIL)
#   make view MOD=sync_fifo         		open testbench waveform in surfer (no rerun); error if .vcd missing
#   make formal MOD=async_fifo   		    run every SymbiYosys task in formal/$(MOD).sby; a FAIL exits nonzero
#   make formal wave MOD=async_fifo		run the proofs in order, open the waveform of the first FAIL
#   make formal view MOD=async_fifo		open a past formal waveform in surfer; error if .vcd missing
#   make trace MOD=async_fifo    		    print a formal counterexample as text
#   make clean                  		    delete build artifacts (build/, *.vcd)

RTL := $(wildcard rtl/*.sv)
TB  := tb/$(MOD)_tb.sv
SIM := build/sim
VCD := $(or $(shell sed -n 's/.*$$dumpfile("\(.*\)").*/\1/p' $(TB) 2>/dev/null),$(MOD)_tb.vcd)
WAVE_STATE := tb/$(MOD).ron
FORMAL := formal/$(MOD).sby
OPEN_FORMAL := $(and $(filter formal,$(MAKECMDGOALS)),$(filter wave view,$(MAKECMDGOALS)))

run:
	@test -n "$(MOD)" || { echo "usage: make MOD=<module>  (e.g. MOD=sync_fifo)"; exit 1; }
	@mkdir -p build
	iverilog -g2012 -s $(MOD)_tb -o $(SIM) $(RTL) $(TB)
	vvp $(SIM)

ifneq ($(OPEN_FORMAL),)
formal:
	@:

pick_trace = awk '/summary: engine_/ {cut = /did not return/} \
	  /summary: .*trace.*: / && !cut {rank = /induction/ ? 1 : 0; if (!n++ || rank < best) {best = rank; vcd = $$NF}} \
	  END {print vcd}' $$dir/logfile.txt

open_vcd = echo "surfer $$vcd"; surfer $$vcd &

show_fail = awk -v vcd="$$vcd" '/Unreached cover statement at/ {sub(/.*Unreached/, "unreached"); print} \
	  /summary: .*trace.*: / {other = vcd != "" && $$NF != vcd} \
	  /summary:   failed assertion/ && !other {sub(/.*summary: +/, ""); print}' $$dir/logfile.txt | sort -u

wave:
	@test -n "$(MOD)" || { echo "usage: make formal wave MOD=<module>"; exit 1; }
	@tasks=$$(sby --dumptasks $(FORMAL)); \
	for t in $${tasks:-all}; do \
	  if [ $$t = all ]; then dir=formal/$(MOD); arg=; else dir=formal/$(MOD)_$$t; arg=$$t; fi; \
	  echo "== $(MOD): $$t =="; \
	  if ! sby -f $(FORMAL) $$arg; then \
	    vcd=$$($(pick_trace)); \
	    echo; echo "FAILED: $(MOD) $$t"; \
	    $(show_fail); \
	    test -f "$$vcd" || { echo "No waveform for this failure"; exit 1; }; \
	    $(open_vcd) \
	    exit 1; \
	  fi; \
	done; echo "PASS: $(MOD), no failure to open"

view:
	@test -n "$(MOD)" || { echo "usage: make formal view MOD=<module>"; exit 1; }
	@dir=$$($(pick_run)); test -n "$$dir" || exit 1; \
	vcd=$$($(pick_trace)); \
	test -f "$$vcd" || { echo "Error: no .vcd found in $$dir/"; exit 1; }; \
	$(open_vcd)
else
wave:
	@test -n "$(MOD)" || { echo "usage: make wave MOD=<module>"; exit 1; }
	@mkdir -p build
	iverilog -g2012 -s $(MOD)_tb -o $(SIM) $(RTL) $(TB)
	-vvp $(SIM)
	surfer $(VCD) $$(test -f $(WAVE_STATE) && echo "-s $(WAVE_STATE)") &

formal:
	@test -n "$(MOD)" || { echo "usage: make formal MOD=<module>  (e.g. MOD=async_fifo)"; exit 1; }
	sby -f $(FORMAL)

view:
	@test -n "$(MOD)" || { echo "usage: make view MOD=<module>"; exit 1; }
	@test -f $(VCD) || { echo "Error: $(VCD) not found (run make wave MOD=$(MOD) first)"; exit 1; }
	surfer $(VCD) $$(test -f $(WAVE_STATE) && echo "-s $(WAVE_STATE)") &
endif

# Echoes MOD's run directory, prompting when the .sby split into several tasks
define pick_run
	test -n "$(MOD)" || { echo "usage: make $@ MOD=<module>  (e.g. MOD=async_fifo)" >&2; exit 1; }; \
	runs=$$(for d in formal/$(MOD)/ formal/$(MOD)_*/; do [ -f "$$d/status" ] && echo "$${d%/}"; done); \
	[ -n "$$runs" ] || { echo "No runs for $(MOD), try: make formal MOD=$(MOD)" >&2; exit 1; }; \
	if [ $$(echo "$$runs" | wc -l) -eq 1 ]; then echo "$$runs"; else \
	  i=0; for d in $$runs; do i=$$((i+1)); \
	    printf '  %d) %-12s %-6s%s\n' $$i "$$(basename $$d | sed 's/^$(MOD)_//')" \
	      "$$(cut -d' ' -f1 $$d/status)" \
	      "$$(find $$d -name trace.yw 2>/dev/null | head -1 | sed 's/.*/counterexample/')" >&2; \
	  done; \
	  printf 'Select task: ' >&2; read n; \
	  sel=$$(echo "$$runs" | sed -n "$${n}p" 2>/dev/null); \
	  [ -d "$$sel" ] || { echo "No task $$n" >&2; exit 1; }; \
	  echo "$$sel"; fi
endef

trace:
	@dir=$$($(pick_run)); test -n "$$dir" || exit 1; \
	yw=$$(find $$dir -name 'trace.yw' 2>/dev/null | head -1); \
	test -n "$$yw" || { echo "Error: no trace.yw in $$dir/, that run has no counterexample"; exit 1; }; \
	yosys-witness display $$yw

clean:
	rm -rf build *.vcd sim_build results.xml

.DEFAULT_GOAL := run
.PHONY: run wave formal view trace clean
