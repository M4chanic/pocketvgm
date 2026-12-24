#include "Vsleep_control.h"
#include "verilated.h"
#include <cstdio>

static Vsleep_control top;
static void step() {
    top.clk_74a = 0; top.clk_sys = 0; top.eval();
    top.clk_74a = 1; top.clk_sys = 1; top.eval();
}
static void steps(int n) { while (n--) step(); }
static int bad = 0;
static void check(bool ok, const char* what) {
    if (!ok) { std::fprintf(stderr, "FAIL: %s\n", what); bad++; }
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    top.savestate_start = 0; top.savestate_load = 0; top.sleep_result_t = 0;
    steps(4);
    check(top.savestate_supported, "supported");
    check(top.savestate_addr == 0x40000000u, "bridge address");
    check(top.savestate_size == 512 && top.savestate_maxloadsize == 512, "size");
    check(top.sleep_req_t == 0, "no initial request");

    top.savestate_start = 1; top.eval();
    check(top.savestate_start_ack, "save ack");
    step(); top.savestate_start = 0; steps(2);
    check(top.sleep_req_t == 1, "save toggle visible in sys");
    check(top.savestate_start_busy, "save busy");
    top.sleep_result_t = 1; steps(16);
    check(!top.savestate_start_busy && top.savestate_start_ok && !top.savestate_start_err,
          "save ok");

    top.savestate_start = 1; step(); top.savestate_start = 0; steps(2);
    check(top.sleep_req_t == 0, "second save toggles back");
    check(!top.savestate_start_ok && top.savestate_start_busy, "second save clears old ok");
    top.sleep_result_t = 0; steps(16);
    check(top.savestate_start_ok && !top.savestate_start_busy, "same result toggles again");

    top.savestate_start = 1; step(); top.savestate_start = 0; steps(2);
    top.sleep_result_t = 2; steps(16);
    check(top.savestate_start_err && !top.savestate_start_busy, "save error");

    top.savestate_load = 1; top.eval();
    check(top.savestate_load_ack, "load ack");
    step(); top.savestate_load = 0; steps(2);
    check(top.sleep_req_t == 3 && top.savestate_load_busy, "load request");
    top.sleep_result_t = 6; steps(16);
    check(top.savestate_load_ok && !top.savestate_load_busy, "load ok");

    top.savestate_load = 1; step(); top.savestate_load = 0; steps(2);
    check(top.sleep_req_t == 1, "second load toggles back");
    top.sleep_result_t = 10; steps(16);
    check(top.savestate_load_err && !top.savestate_load_busy, "load error");

    if (!bad) std::fprintf(stderr, "Sleep control: OK\n");
    return bad ? 1 : 0;
}
