#include "Vsleep_control.h"
#include "verilated.h"
#include <cstdio>

static Vsleep_control top;
static void step() {
    top.clk_74a = 0; top.clk_sys = 0; top.eval();
    top.clk_74a = 1; top.clk_sys = 1; top.eval();
}
static void steps(int n) { while (n--) step(); }
static void save_request() {
    // core_bridge_cmd удерживает запрос несколько тактов до возврата в IDLE.
    top.savestate_start = 1; steps(2); top.savestate_start = 0; steps(2);
}
static void load_request() {
    top.savestate_load = 1; steps(2); top.savestate_load = 0; steps(2);
}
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
    top.savestate_start = 0;
    save_request();
    check(top.sleep_req_t == 1, "held save is one toggle in sys");
    check(top.savestate_start_busy, "save busy");
    top.sleep_result_t = 1; steps(16);
    check(!top.savestate_start_busy && top.savestate_start_ok && !top.savestate_start_err,
          "save ok");

    save_request();
    check(top.sleep_req_t == 0, "second save toggles back");
    check(!top.savestate_start_ok && top.savestate_start_busy, "second save clears old ok");
    top.sleep_result_t = 0; steps(16);
    check(top.savestate_start_ok && !top.savestate_start_busy, "same result toggles again");

    save_request();
    top.sleep_result_t = 2; steps(16);
    check(top.savestate_start_err && !top.savestate_start_busy, "save error");

    top.savestate_load = 1; top.eval();
    check(top.savestate_load_ack, "load ack");
    top.savestate_load = 0;
    load_request();
    check(top.sleep_req_t == 3 && top.savestate_load_busy, "held load is one request");
    top.sleep_result_t = 6; steps(16);
    check(top.savestate_load_ok && !top.savestate_load_busy, "load ok");

    load_request();
    check(top.sleep_req_t == 1, "second load toggles back");
    top.sleep_result_t = 10; steps(16);
    check(top.savestate_load_err && !top.savestate_load_busy, "load error");

    if (!bad) std::fprintf(stderr, "Sleep control: OK\n");
    return bad ? 1 : 0;
}
