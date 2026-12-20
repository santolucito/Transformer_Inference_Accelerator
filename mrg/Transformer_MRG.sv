`timescale 1ns/1ps

// Wishbone wrapper that puts Transformer_Block_Top on a Manhattan Reasoning Gym (mrg) cloud FPGA.
// The port list is the fixed contract the mrg SoC binds by name.
//
// Register map. Byte address = 4 * word (what app.read / app.write and mrg read / mrg write take).
// Matrices are one word per row, column c in byte c (bits 8c+7 .. 8c), signed INT8.
//   word  0- 3  X      word  4- 7  WQ     word  8-11  WK     word 12-15  WV
//   word 16-19  WO8    word 20-23  W1     word 24-27  W2
//   word 28 gamma1   29 beta1   30 b1   31 b2   32 gamma2   33 beta2      (vector element c in byte c)
//   word 64  write: any value starts one inference with the inputs above
//   word 65  read:  bit 0 busy, bit 1 done (stays set until the next start)
//   word 66  read:  clock cycles from start to done of the last inference
//   word 68-71  read: output Z8, one row per word, same byte layout
// Every input word reads back what was written.
module transformer_mrg (
    input  wire        clk,
    input  wire        rst,
    input  wire        wb_cyc,
    input  wire        wb_stb,
    input  wire        wb_we,
    input  wire [8:0]  wb_adr,
    input  wire [31:0] wb_dat_w,
    input  wire [3:0]  wb_sel,
    output reg  [31:0] wb_dat_r,
    output reg         wb_ack
);
    localparam int N_IN = 34;

    logic [31:0] regs [0:N_IN-1];
    logic        start, done_seen;
    logic [31:0] cycles, counter;

    wire signed [7:0] X [0:3][0:3], WQ [0:3][0:3], WK [0:3][0:3], WV [0:3][0:3];
    wire signed [7:0] WO8 [0:3][0:3], W1 [0:3][0:3], W2 [0:3][0:3], Z8 [0:3][0:3];
    wire signed [7:0] gamma1 [0:3], beta1 [0:3], b1 [0:3], b2 [0:3], gamma2 [0:3], beta2 [0:3];
    wire busy, done;

    for (genvar r = 0; r < 4; r++) begin : g_r
        for (genvar c = 0; c < 4; c++) begin : g_c
            assign X[r][c]   = regs[ 0 + r][8*c +: 8];
            assign WQ[r][c]  = regs[ 4 + r][8*c +: 8];
            assign WK[r][c]  = regs[ 8 + r][8*c +: 8];
            assign WV[r][c]  = regs[12 + r][8*c +: 8];
            assign WO8[r][c] = regs[16 + r][8*c +: 8];
            assign W1[r][c]  = regs[20 + r][8*c +: 8];
            assign W2[r][c]  = regs[24 + r][8*c +: 8];
        end
    end
    for (genvar c = 0; c < 4; c++) begin : g_v
        assign gamma1[c] = regs[28][8*c +: 8];
        assign beta1[c]  = regs[29][8*c +: 8];
        assign b1[c]     = regs[30][8*c +: 8];
        assign b2[c]     = regs[31][8*c +: 8];
        assign gamma2[c] = regs[32][8*c +: 8];
        assign beta2[c]  = regs[33][8*c +: 8];
    end

    Transformer_Block_Top u_block (
        .clk(clk), .reset(rst), .start(start),
        .X(X), .WQ(WQ), .WK(WK), .WV(WV), .WO8(WO8),
        .gamma1(gamma1), .beta1(beta1), .W1(W1), .W2(W2), .b1(b1), .b2(b2),
        .gamma2(gamma2), .beta2(beta2),
        .Z8(Z8), .busy(busy), .done(done)
    );

    wire active = wb_cyc & wb_stb & ~wb_ack;
    wire write  = active & wb_we;

    always_ff @(posedge clk) begin
        if (rst) begin
            wb_ack <= 1'b0;
            start <= 1'b0;
            done_seen <= 1'b0;
            cycles <= 32'd0;
            counter <= 32'd0;
            for (int i = 0; i < N_IN; i++) regs[i] <= 32'd0;
        end else begin
            wb_ack <= active;
            start <= write && wb_adr == 9'd64 && !busy;
            if (start) begin
                done_seen <= 1'b0;
                counter <= 32'd1;
            end else if (busy) begin
                counter <= counter + 32'd1;
            end
            if (done) begin
                done_seen <= 1'b1;
                cycles <= counter;
            end
            if (write && wb_adr < N_IN) regs[wb_adr] <= wb_dat_w;

            if (wb_adr < N_IN)                       wb_dat_r <= regs[wb_adr];
            else if (wb_adr == 9'd65)                wb_dat_r <= {30'd0, done_seen, busy};
            else if (wb_adr == 9'd66)                wb_dat_r <= cycles;
            else if (wb_adr >= 9'd68 && wb_adr < 9'd72)
                wb_dat_r <= {Z8[wb_adr - 68][3], Z8[wb_adr - 68][2], Z8[wb_adr - 68][1], Z8[wb_adr - 68][0]};
            else                                     wb_dat_r <= 32'd0;
        end
    end
endmodule
