`timescale 1ns/1ps

// Checks mrg/build/transformer_mrg.v (the converted design behind the Wishbone wrapper) against the
// original SystemVerilog Transformer_Block_Top on the same inputs. Run with mrg/check_wrapper.sh.
module wrapper_tb;
    logic clk = 0, rst = 1;
    always #5 clk = ~clk;

    // The original block, driven directly.
    logic start = 0;
    logic signed [7:0] X [0:3][0:3], WQ [0:3][0:3], WK [0:3][0:3], WV [0:3][0:3];
    logic signed [7:0] WO8 [0:3][0:3], W1 [0:3][0:3], W2 [0:3][0:3];
    logic signed [7:0] gamma1 [0:3], beta1 [0:3], b1 [0:3], b2 [0:3], gamma2 [0:3], beta2 [0:3];
    wire  signed [7:0] Z8 [0:3][0:3];
    wire busy, done;
    Transformer_Block_Top ref_block (.clk(clk), .reset(rst), .start(start), .X(X), .WQ(WQ), .WK(WK), .WV(WV), .WO8(WO8),
        .gamma1(gamma1), .beta1(beta1), .W1(W1), .W2(W2), .b1(b1), .b2(b2), .gamma2(gamma2), .beta2(beta2),
        .Z8(Z8), .busy(busy), .done(done));

    // The board design, driven over its bus the way the mrg SoC does.
    logic cyc = 0, stb = 0, we = 0; logic [8:0] adr = 0; logic [31:0] dw = 0, r; wire [31:0] dr; wire ack;
    transformer_mrg dut (.clk(clk), .rst(rst), .wb_cyc(cyc), .wb_stb(stb), .wb_we(we), .wb_adr(adr),
        .wb_dat_w(dw), .wb_sel(4'hf), .wb_dat_r(dr), .wb_ack(ack));

    task automatic bus(input logic wr, input logic [8:0] a, input logic [31:0] d);
        @(negedge clk); cyc = 1; stb = 1; we = wr; adr = a; dw = d;
        do @(posedge clk); while (!ack);
        r = dr; @(negedge clk); cyc = 0; stb = 0; we = 0;
    endtask

    `define ROW(m, i) {m[i][3], m[i][2], m[i][1], m[i][0]}
    `define VEC(v) {v[3], v[2], v[1], v[0]}

    int t, i, c, ref_cycles, bad = 0;
    initial begin
        repeat (3) @(posedge clk); rst = 0;
        for (t = 0; t < 12; t++) begin
            for (i = 0; i < 4; i++) begin
                for (c = 0; c < 4; c++) begin
                    X[i][c] = $urandom_range(128, 0) - 64;
                    WQ[i][c] = $urandom_range(32, 0) - 16;  WK[i][c] = $urandom_range(32, 0) - 16;
                    WV[i][c] = $urandom_range(32, 0) - 16;  WO8[i][c] = $urandom_range(32, 0) - 16;
                    W1[i][c] = $urandom_range(64, 0) - 32;  W2[i][c] = $urandom_range(64, 0) - 32;
                end
                gamma1[i] = t == 0 ? 16 : $urandom_range(32, 0);  gamma2[i] = t == 0 ? 16 : $urandom_range(32, 0);
                beta1[i] = $urandom_range(16, 0) - 8;  beta2[i] = $urandom_range(16, 0) - 8;
                b1[i] = $urandom_range(16, 0) - 8;     b2[i] = $urandom_range(16, 0) - 8;
            end
            // Reference: one start pulse, count cycles to done.
            @(negedge clk); start = 1; @(negedge clk); start = 0; ref_cycles = 1;
            while (!done) begin @(posedge clk); ref_cycles++; end
            // Board design: load every word, start, poll status, read Z8.
            for (i = 0; i < 4; i++) begin
                bus(1, 0 + i, `ROW(X, i));   bus(1, 4 + i, `ROW(WQ, i));  bus(1, 8 + i, `ROW(WK, i));
                bus(1, 12 + i, `ROW(WV, i)); bus(1, 16 + i, `ROW(WO8, i)); bus(1, 20 + i, `ROW(W1, i)); bus(1, 24 + i, `ROW(W2, i));
            end
            bus(1, 28, `VEC(gamma1)); bus(1, 29, `VEC(beta1)); bus(1, 30, `VEC(b1));
            bus(1, 31, `VEC(b2));     bus(1, 32, `VEC(gamma2)); bus(1, 33, `VEC(beta2));
            bus(1, 64, 1);
            do bus(0, 65, 0); while (r[1] != 1);
            bus(0, 66, 0);
            $write("test %0d: %0d cycles (reference %0d), Z8 rows", t, r, ref_cycles);
            for (i = 0; i < 4; i++) begin
                bus(0, 68 + i, 0);
                $write(" %h", r);
                if (r !== `ROW(Z8, i)) begin bad++; $write("(ref %h)", `ROW(Z8, i)); end
            end
            $write("\n");
        end
        if (bad == 0) $display("PASS: the board design matches Transformer_Block_Top on every output row");
        else $display("FAIL: %0d rows differ", bad);
        $finish;
    end
endmodule
