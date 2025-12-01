`timescale 1ns / 1ns

module pipe_buffer #(
    parameter type T     = logic [31:0],
    parameter int  DEPTH = 2     // used for the internal FIFO
)(
    input  logic clk_i,
    input  logic rst_i,

    // Upstream (producer) side
    input  T     data_in,
    input  logic valid_in,
    output logic ready_in,

    // Downstream (consumer) side
    output T     data_out,
    output logic valid_out,
    input  logic ready_out
);

    // -----------------------------
    // Internal FIFO signals
    // -----------------------------
    logic fifo_full;
    logic fifo_empty;

    T     fifo_rdata;
    logic fifo_rd_en;
    logic fifo_wr_en;

    // Write side: push when producer has valid and FIFO not full
    assign ready_in   = !fifo_full;
    assign fifo_wr_en = valid_in && ready_in;

    // -----------------------------
    // Staging register for FWFT
    // -----------------------------
    T     stage_data;
    logic stage_valid;

    // Downstream sees the staging register
    assign data_out  = stage_data;
    assign valid_out = stage_valid;

    // We want to pull from FIFO into the staging reg when:
    //  - staging reg is empty, AND
    //  - FIFO is not empty.
    wire need_fill_stage = (!stage_valid) && (!fifo_empty);

    // Actually read from FIFO when we need to fill the stage
    assign fifo_rd_en = need_fill_stage;

    // Pop the staging reg when consumer fires handshake
    wire pop_stage = stage_valid && ready_out;

    // -----------------------------
    // FIFO instance (non-FWFT)
    // -----------------------------
    fifo #(
        .T    (T),
        .DEPTH(DEPTH)
    ) u_fifo (
        .clk_i   (clk_i),
        .reset_i (rst_i),

        // write side
        .wdata_i (data_in),
        .wr_en_i (fifo_wr_en),
        .full_o  (fifo_full),

        // read side
        .rdata_o (fifo_rdata),
        .rd_en_i (fifo_rd_en),
        .empty_o (fifo_empty)
    );

    // -----------------------------
    // Staging register behavior
    // -----------------------------
    always_ff @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            stage_data  <= '0;
            stage_valid <= 1'b0;
        end else begin
            // Pop stage when consumer takes the word
            if (pop_stage) begin
                stage_valid <= 1'b0;
                // stage_data can be left as-is; it'll be overwritten when we refill
            end

            // If stage is empty and FIFO provides a new word this cycle,
            // capture it. (Assumes fifo_rdata is valid on same cycle as rd_en_i.)
            if (fifo_rd_en) begin
                stage_data  <= fifo_rdata;
                stage_valid <= 1'b1;
            end
        end
    end

endmodule
