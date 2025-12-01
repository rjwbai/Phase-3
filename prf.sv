`timescale 1ns / 1ns

module prf #(
    parameter int NREGS = 128,
    parameter int XLEN  = 32
)(
    input  logic              clk_i,
    input  logic              rst_i,

    // Write port
    input  logic              wb_en_i,
    input  logic [$clog2(NREGS)-1:0] wb_addr_i,
    input  logic [XLEN-1:0]   wb_data_i,

    // Read port: rs1
    input  logic [$clog2(NREGS)-1:0] rs1_i,
    input  logic              rs1_used_i,
    output logic [XLEN-1:0]   rs1_data_o,

    // Read port: rs2
    input  logic [$clog2(NREGS)-1:0] rs2_i,
    input  logic              rs2_used_i,
    output logic [XLEN-1:0]   rs2_data_o
);

    // 128 physical registers of 32 bits
    logic [XLEN-1:0] pregs [0:NREGS-1];

    integer i;

    // Synchronous write
    always_ff @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            for (i = 0; i < NREGS; i++) begin
                pregs[i] <= '0;
            end
        end else begin
            if (wb_en_i && (wb_addr_i != 7'd0)) begin
                // Optional: keep phys reg 0 as hardwired zero
                pregs[wb_addr_i] <= wb_data_i;
            end
        end
    end

    // Combinational reads
    always_comb begin
        // defaults
        rs1_data_o = '0;
        rs2_data_o = '0;

        if (rs1_used_i) begin
            rs1_data_o = (rs1_i == 7'd0) ? '0 : pregs[rs1_i];
        end

        if (rs2_used_i) begin
            rs2_data_o = (rs2_i == 7'd0) ? '0 : pregs[rs2_i];
        end
        
            // DEBUG (optional, for a few cycles)
        // synthesis translate_off
        if (rs1_used_i && ^rs1_i === 1'bx) begin
            $display("[%0t] PRF: rs1_i is X! rs1_i=%b", $time, rs1_i);
        end
        if (rs2_used_i && ^rs2_i === 1'bx) begin
            $display("[%0t] PRF: rs2_i is X! rs2_i=%b", $time, rs2_i);
        end
        // synthesis translate_on
    end

endmodule
