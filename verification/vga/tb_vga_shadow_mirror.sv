// Compare the CPU's full-word read port and the VGA shadow after stores,
// including partial writes and addresses that alias after index truncation.
module tb_vga_shadow_mirror;
    logic clk = 0;
    always #5 clk = ~clk;

    logic        dm_wr = 0;
    logic [31:0] addr = 0, wr_data = 0;
    logic [2:0]  dm_ctrl = 0;
    logic [31:0] cpu_rd_data;
    logic [3:0]  dbg_wr_be;
    logic [31:0] dbg_wr_data;
    logic [31:0] shadow_rd_data;

    // Access widths as the control unit encodes them.
    localparam logic [2:0] CTRL_BYTE = 3'b000;
    localparam logic [2:0] CTRL_HALF = 3'b001;
    localparam logic [2:0] CTRL_WORD = 3'b010;

    data_memory #(.DMEM_DEPTH(16)) u_cpu_mem (
        .clk        (clk),
        .addr       (addr),
        .wr_data    (wr_data),
        .dm_wr      (dm_wr),
        .dm_ctrl    (dm_ctrl),
        .rd_data    (cpu_rd_data),
        .dbg_wr_be  (dbg_wr_be),
        .dbg_wr_data(dbg_wr_data),
        .wr_en_loader(1'b0),
        .wr_addr_loader(32'd0),
        .wr_data_loader(32'd0)
    );

    vga_mem_shadow #(.DEPTH(16)) u_shadow (
        .wr_clk (clk),
        .wr_en  (dm_wr),
        .wr_addr(addr),
        .wr_data(dbg_wr_data),
        .wr_be  (dbg_wr_be),
        .rd_clk (clk),
        .rd_addr(addr),
        .rd_data(shadow_rd_data)
    );

    task automatic expect_word(input logic [31:0] a, input logic [31:0] expected);
        // The CPU captures the address at the falling edge. The shadow
        // returns it on the following rising edge.
        @(posedge clk); #1;
        if (cpu_rd_data !== expected || shadow_rd_data !== expected)
            $fatal(1, "addr %08x: expected %08x, cpu %08x, shadow %08x",
                   a, expected, cpu_rd_data, shadow_rd_data);
    endtask

    task automatic store_and_check(input logic [31:0] a, input logic [31:0] d,
                                   input logic [2:0] ctrl, input logic [31:0] expected);
        @(negedge clk);
        addr = a;
        wr_data = d;
        dm_ctrl = ctrl;
        dm_wr = 1'b1;
        @(negedge clk);
        dm_wr = 1'b0;
        dm_ctrl = CTRL_WORD;
        expect_word(a, expected);
    endtask

    task automatic read_and_check(input logic [31:0] a, input logic [31:0] expected);
        @(posedge clk); #1;
        addr = a;
        expect_word(a, expected);
    endtask

    initial begin
        store_and_check(32'd0, 32'hAABBCCDD, CTRL_WORD, 32'hAABBCCDD);
        store_and_check(32'd1, 32'h00000011, CTRL_BYTE, 32'hAABB11DD);
        store_and_check(32'd2, 32'h00001234, CTRL_HALF, 32'h123411DD);
        store_and_check(32'd4, 32'hFFFFFFFF, CTRL_WORD, 32'hFFFFFFFF);
        store_and_check(32'd4, 32'h00005678, CTRL_HALF, 32'hFFFF5678);
        store_and_check(32'd6, 32'h00009ABC, CTRL_HALF, 32'h9ABC5678);
        store_and_check(32'd8, 32'h00000000, CTRL_WORD, 32'h00000000);
        store_and_check(32'd8, 32'h000000FF, CTRL_BYTE, 32'h000000FF);

        // Word 16 of a 16-word memory uses the same index as word 0.
        store_and_check(32'd64, 32'hDEADBEEF, CTRL_WORD, 32'hDEADBEEF);
        read_and_check(32'd0, 32'hDEADBEEF);
        read_and_check(32'd4, 32'h9ABC5678);
        $display("PASS: VGA shadow matches the CPU data memory");
        $finish;
    end
endmodule
