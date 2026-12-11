#include "Vfile_size_cdc.h"
#include "verilated.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>

static Vfile_size_cdc top;
static uint64_t ticks = 0;

static void run(unsigned units) {
    for (unsigned i = 0; i < units; ++i) {
        top.clk_write = ((ticks / 5) & 1) != 0;
        top.clk_read = ((ticks / 7) & 1) != 0;
        top.eval();
        ++ticks;
    }
}

static void require(bool condition, const char* message) {
    if (!condition) {
        std::fprintf(stderr, "FAIL tick %llu: %s (out=%08x)\n",
                     static_cast<unsigned long long>(ticks), message,
                     top.requested_file_size);
        std::exit(1);
    }
}

static void publish(uint16_t slot, uint32_t size) {
    top.source_slot_id = slot;
    top.source_file_size = size;
    top.requested_slot_id = slot;
    top.eval();
    for (unsigned i = 0; i < 800 && top.requested_file_size != size; ++i) {
        run(1);
    }
    require(top.requested_file_size == size, "published size did not arrive");
    run(40);
    require(top.requested_file_size == size, "published size was not stable");
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    top.reset_n = 0;
    top.source_slot_id = 0;
    top.source_file_size = 0;
    top.requested_slot_id = 1;
    run(60);
    top.reset_n = 1;
    run(20);
    require(top.requested_file_size == 0xFFFFFFFFu, "mailbox must start pending");

    publish(1, 0);
    top.requested_slot_id = 2;
    top.eval();
    require(top.requested_file_size == 0xFFFFFFFFu, "wrong slot must not see a size");

    publish(2, 0xAAAAAAAAu);
    publish(1, 0xAAAAAAAAu);
    publish(1, 0x55555555u);
    publish(3, 0x80000001u);
    publish(2, 0x7FFFFFFEu);
    publish(1, 0xDEADBEEFu);

    top.source_slot_id = 2;
    top.source_file_size = 0x01020304u;
    top.requested_slot_id = 2;
    run(30);
    top.source_slot_id = 1;
    top.source_file_size = 0xDEADBEEFu;
    run(400);
    require(top.requested_file_size == 0xFFFFFFFFu,
            "unstable source must not be published");

    uint32_t state = 0x12345678u;
    for (unsigned i = 0; i < 256; ++i) {
        state ^= state << 13;
        state ^= state >> 17;
        state ^= state << 5;
        const uint16_t slot = i % 3 + 1;
        const uint32_t size = state & 0x7FFFFFFFu;
        publish(slot, size);
    }

    top.requested_slot_id = 3;
    top.eval();
    require(top.requested_file_size == 0xFFFFFFFFu,
            "last mailbox entry leaked into another slot");

    std::puts("FILE SIZE CDC OK: pending/tag/zero/256 changes");
    top.final();
    return 0;
}
