`timescale 1ns / 1ps
import buffer_pkgs::*;

module writeback_module #(
    parameter type AO = alu_out_t,
    parameter type BO = branch_out_t,
    parameter type LO = lsu_out_t
)(
    input  logic clk_i,
    input  logic rst_i,

    // ----------------------------
    // From ALU skid buffer
    // ----------------------------
    input  logic asb_valid_i,
    output logic asb_ready_o,
    input  AO    asb_data_i,

    // ----------------------------
    // From BRANCH skid buffer
    // ----------------------------
    input  logic bsb_valid_i,
    output logic bsb_ready_o,
    input  BO    bsb_data_i,

    // ----------------------------
    // From LSU skid buffer
    // ----------------------------
    input  logic lsb_valid_i,
    output logic lsb_ready_o,
    input  LO    lsb_data_i,

    // ----------------------------
    // To PRF (via dispatch_module)
    // ----------------------------
    output logic                         wb_en_o,
    output logic [$clog2(buffer_pkgs::PREGS)-1:0] wb_addr_o,
    output logic [32-1:0]                wb_data_o,

    // ----------------------------
    // To CDB (global wakeup bus)
    // Tag is physical dest register
    // ----------------------------
    output logic                         cdb_valid_o,
    output logic [$clog2(buffer_pkgs::PREGS)-1:0] cdb_tag_o
);

    localparam int PREGS   = buffer_pkgs::PREGS;
    localparam int PREG_W  = $clog2(PREGS);
    localparam int XLEN    = 32;

    // Internal selected writeback info
    typedef enum logic [1:0] {
        WB_NONE  = 2'b00,
        WB_ALU   = 2'b01,
        WB_BRANCH= 2'b10,
        WB_LSU   = 2'b11
    } wb_src_e;

    wb_src_e wb_src_sel;

    logic [PREG_W-1:0] wb_addr_comb;
    logic [XLEN-1:0]   wb_data_comb;
    logic              wb_en_comb;

    // ------------------------------------------------------------
    // Simple priority arbitration:
    //   Prefer LSU, then ALU, then BRANCH
    //   (You can change this if you want different priority.)
    // ------------------------------------------------------------
    always_comb begin
        // defaults
        wb_src_sel  = WB_NONE;
        wb_en_comb  = 1'b0;
        wb_addr_comb= '0;
        wb_data_comb= '0;

        // Backpressure to all skid buffers by default
        asb_ready_o = 1'b0;
        bsb_ready_o = 1'b0;
        lsb_ready_o = 1'b0;

        // LSU highest priority (loads matter)
        if (lsb_valid_i) begin
            wb_src_sel   = WB_LSU;
            wb_en_comb   = 1'b1;
            wb_addr_comb = lsb_data_i.rd_addr;
            wb_data_comb = lsb_data_i.rd_val;
            lsb_ready_o  = 1'b1;
        end
        // Then ALU
        else if (asb_valid_i) begin
            wb_src_sel   = WB_ALU;
            wb_en_comb   = 1'b1;
            wb_addr_comb = asb_data_i.rd_addr;
            wb_data_comb = asb_data_i.rd_val;
            asb_ready_o  = 1'b1;
        end
        // Then BRANCH (e.g., JAL/JALR with rd)
        else if (bsb_valid_i) begin
            wb_src_sel   = WB_BRANCH;
            wb_en_comb   = 1'b1;
            wb_addr_comb = bsb_data_i.rd_addr;
            wb_data_comb = bsb_data_i.rd_val;
            bsb_ready_o  = 1'b1;
        end

        // If rd_addr==0 (no dest), you *could* turn off write:
        // this relies on FU setting rd_addr=0 when no dest.
        if (wb_en_comb && (wb_addr_comb == '0)) begin
            wb_en_comb = 1'b0;
        end
    end

    // ------------------------------------------------------------
    // Registered outputs (optional; can also be purely combinational)
    // ------------------------------------------------------------
    always_ff @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            wb_en_o     <= 1'b0;
            wb_addr_o   <= '0;
            wb_data_o   <= '0;
            cdb_valid_o <= 1'b0;
            cdb_tag_o   <= '0;
        end else begin
            wb_en_o     <= wb_en_comb;
            wb_addr_o   <= wb_addr_comb;
            wb_data_o   <= wb_data_comb;

            // CDB mirrors PRF write (broadcast phys dest)
            cdb_valid_o <= wb_en_comb;
            cdb_tag_o   <= wb_addr_comb;
        end
    end

    // Optional debug
    // synthesis translate_off
    always_ff @(posedge clk_i) begin
        if (!rst_i && wb_en_comb) begin
            $display("[%0t][WB] src=%0d rd_p=%0d data=0x%08x",
                     $time, wb_src_sel, wb_addr_comb, wb_data_comb);
        end
    end
    // synthesis translate_on

endmodule
