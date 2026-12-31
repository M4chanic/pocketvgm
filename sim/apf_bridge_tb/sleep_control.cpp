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
static void save_request() {
    // core_bridge_cmd держит запрос до ack; ответ обязан уже нести busy=1.
    top.savestate_start = 1; step();
    check(top.savestate_start_ack && top.savestate_start_busy, "save ack with busy");
    steps(2);
    check(!top.savestate_start_ack, "save ack is a pulse");
    top.savestate_start = 0; step();
}
static void load_request() {
    top.savestate_load = 1; step();
    check(top.savestate_load_ack && top.savestate_load_busy, "load ack with busy");
    steps(2);
    check(!top.savestate_load_ack, "load ack is a pulse");
    top.savestate_load = 0; step();
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    top.savestate_start = 0; top.savestate_load = 0; top.sleep_result_t = 0;
    steps(4);
    check(top.savestate_supported, "supported");
    check(top.savestate_addr == 0x40000000u, "bridge address");
    check(top.savestate_size == 512 && top.savestate_maxloadsize == 512, "size");
    check(top.sleep_req_t == 0, "no initial request");
    check(top.sleep_debug == 0, "no initial debug state");

    save_request();
    check(top.sleep_req_t == 1, "held save is one toggle in sys");
    check(top.savestate_start_busy, "save busy");
    top.sleep_result_t = 1; steps(16);
    check(!top.savestate_start_busy && top.savestate_start_ok && !top.savestate_start_err,
          "save ok");
    check((top.sleep_debug >> 12) == 1 && (top.sleep_debug & 0x40),
          "save count and ok remain visible");

    save_request();
    check(top.sleep_req_t == 0, "second save toggles back");
    check(!top.savestate_start_ok && top.savestate_start_busy, "second save clears old ok");
    top.sleep_result_t = 0; steps(16);
    check(top.savestate_start_ok && !top.savestate_start_busy, "same result toggles again");

    save_request();
    top.sleep_result_t = 2; steps(16);
    check(top.savestate_start_err && !top.savestate_start_busy, "save error");

    load_request();
    check(top.sleep_req_t == 3 && top.savestate_load_busy, "held load is one request");
    top.sleep_result_t = 6; steps(16);
    check(top.savestate_load_ok && !top.savestate_load_busy, "load ok");
    check(((top.sleep_debug >> 8) & 0xF) == 1 && (top.sleep_debug & 0x08),
          "load count and ok remain visible");

    load_request();
    check(top.sleep_req_t == 1, "second load toggles back");
    top.sleep_result_t = 10; steps(16);
    check(top.savestate_load_err && !top.savestate_load_busy, "load error");

    if (!bad) std::fprintf(stderr, "Sleep control: OK\n");
    return bad ? 1 : 0;
}
