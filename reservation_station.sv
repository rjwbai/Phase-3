`timescale 1ns / 1ns
import buffer_pkgs::*;

module reservation_station #(
    parameter type RS_ENTRY_T = rs_entry_t,
    parameter int  RS_DEPTH   = 8
)(
    input  logic      clk_i,
    input  logic      rst_i,

    // From dispatch
    input  logic      disp_valid_i,
    output logic      disp_ready_o,
    input  RS_ENTRY_T disp_entry_i,

    // To execution unit
    output logic      issue_valid_o,
    input  logic      issue_ready_i,
    output RS_ENTRY_T issue_entry_o,
    
    // from EX/WB (broadcast result tag)
    input  logic      cdb_valid_i,
    input  logic [6:0] cdb_tag_i,

    // ---- DEBUG OUTPUTS ----
    output logic [RS_DEPTH-1:0] dbg_valid_vec,
    output logic [RS_DEPTH-1:0] dbg_free_mask,
    output logic                dbg_have_free,
    output logic                dbg_do_insert
);


    RS_ENTRY_T entries [RS_DEPTH];

    logic [RS_DEPTH-1:0] valid_vec;
    logic [RS_DEPTH-1:0] ready_vec;

    // mirror validity / ready bits
    always_comb begin
        for (int i = 0; i < RS_DEPTH; i++) begin
            valid_vec[i] = entries[i].valid;
            ready_vec[i] = entries[i].ready;
        end
    end

    // ---------------- Dispatch side: free slot ----------------
    logic [RS_DEPTH-1:0] free_mask;
    assign free_mask = ~valid_vec;

    logic [$clog2(RS_DEPTH)-1:0] free_idx;
    logic                        have_free;

    prioritydecoder #(.WIDTH(RS_DEPTH)) u_dec_free (
        .in   (free_mask),
        .out  (free_idx),
        .valid(have_free)
    );

    logic do_insert;
    assign disp_ready_o = have_free;
    assign do_insert   = disp_valid_i && disp_ready_o;

    // ---------------- Issue side: ready slot ----------------
    logic [RS_DEPTH-1:0] issue_mask;
    assign issue_mask = valid_vec & ready_vec;

    logic [$clog2(RS_DEPTH)-1:0] issue_idx;
    logic                        have_issue;

    prioritydecoder #(.WIDTH(RS_DEPTH)) u_dec_issue (
        .in   (issue_mask),
        .out  (issue_idx),
        .valid(have_issue)
    );

    assign issue_valid_o = have_issue;
    assign issue_entry_o = entries[issue_idx];

    logic do_issue;
    assign do_issue = issue_valid_o && issue_ready_i;

    // ---------------- Sequential behavior ----------------
    always_ff @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            for (int i = 0; i < RS_DEPTH; i++) begin
                entries[i]          <= '0;
                entries[i].valid    <= 1'b0;
                entries[i].ready    <= 1'b0;
                entries[i].rs1_rdy  <= 1'b0;
                entries[i].rs2_rdy  <= 1'b0;
            end
        end else begin
            // 1) Wakeup via CDB
            if (cdb_valid_i) begin
                for (int i=0; i<RS_DEPTH; i++) begin
                    if (entries[i].valid) begin
                        if (!entries[i].rs1_rdy && (entries[i].rs1_tag == cdb_tag_i))
                            entries[i].rs1_rdy <= 1'b1;
                        if (!entries[i].rs2_rdy && (entries[i].rs2_tag == cdb_tag_i))
                            entries[i].rs2_rdy <= 1'b1;
                    end
                end
            end

            // 2) Insert from dispatch
            if (do_insert) begin
                entries[free_idx]       <= disp_entry_i;
                entries[free_idx].valid <= 1'b1;  // ←←← **CRITICAL**
                // optional immediate wakeup
                if (cdb_valid_i && !disp_entry_i.rs1_rdy && (disp_entry_i.rs1_tag == cdb_tag_i))
                    entries[free_idx].rs1_rdy <= 1'b1;
                if (cdb_valid_i && !disp_entry_i.rs2_rdy && (disp_entry_i.rs2_tag == cdb_tag_i))
                    entries[free_idx].rs2_rdy <= 1'b1;
            end

            // 3) Clear on issue (not in your current test because issue_ready_i=0)
            if (do_issue && !(do_insert && (issue_idx == free_idx))) begin
                entries[issue_idx].valid <= 1'b0;
                entries[issue_idx].ready <= 1'b0;
            end

            // 4) Update ready flag for each entry
            for (int i = 0; i < RS_DEPTH; i++) begin
                if (entries[i].valid)
                    entries[i].ready <= entries[i].rs1_rdy & entries[i].rs2_rdy;
                else
                    entries[i].ready <= 1'b0;
            end
        end
    end
    
    always_ff @(posedge clk_i) begin
      if (!rst_i) begin
        $display("[%0t][RS %m] do_insert=%0b free_idx=%0d have_free=%0b valid_vec=%b free_mask=%b",
                 $time, do_insert, free_idx, have_free, valid_vec, free_mask);
      end
    end

    // ------------------------------------------------
    // Debug signal assignments
    // ------------------------------------------------
    assign dbg_valid_vec  = valid_vec;
    assign dbg_free_mask  = free_mask;
    assign dbg_have_free  = have_free;
    assign dbg_do_insert  = do_insert;

endmodule

