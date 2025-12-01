`timescale 1ns / 1ps
import buffer_pkgs::*;

module rob_module#(
    parameter int DEPTH = 16,
    parameter type R = rename_t
    )(
    input  logic clk_i,
    input  logic rst_i,
   
    // rename/dispatch side info (not used yet in this skeleton)
    input  R      data_i,
   
    // allocate interface from dispatch
    input  logic        alloc_valid_i,
    output logic        alloc_ready_o,
    input  logic        alloc_has_dest_i,
    input  logic [4:0]  alloc_arch_rd_i,
    input  logic [6:0]  alloc_dest_preg_i,
    input  logic [6:0]  alloc_old_preg_i,
    input  logic        alloc_is_branch_i,
    input  logic [31:0] alloc_pc_i,
    output logic [$clog2(DEPTH)-1:0] alloc_rob_index_o,
   
    // === checkpoint / recovery interface (for speculation) ===
    // dispatch snapshots these when you allocate a branch
    output logic [$clog2(DEPTH)-1:0] chkpt_tail_o,
    output logic [$clog2(DEPTH)  :0] chkpt_used_count_o,
    //recovery/redirect unit drives these
    input  logic                     recover_i,
    input  logic [$clog2(DEPTH)-1:0] recover_tail_i,
    input  logic [$clog2(DEPTH)  :0] recover_used_count_i,
   
   
    //Interface with EX/WB stage
    //update completion status/ driven by FUs
    input logic complete_valid_i,
    input logic [$clog2(DEPTH)-1:0] complete_rob_index_i,
    input logic complete_mispredict_i,
   
    //commit stage interface
    input logic commit_ready_i,
    output logic commit_valid_o,
    output rob_entry_t commit_entry_o,//rob table head ptr
    output logic [$clog2(DEPTH)-1:0] commit_rob_index_o
   
   
    );

    localparam int PTR_W = $clog2(DEPTH);

    // ROB storage
    rob_entry_t rob[DEPTH];
    // head = commit pointer
    logic [PTR_W-1:0] head_current, head_next;
    // tail = allocate pointer
    logic [PTR_W-1:0] tail_current, tail_next;
    // number of used entries in ROB
    logic [PTR_W  :0] num_used_current, num_used_next;
    // status
    logic full, empty;
    assign full  = (num_used_current == DEPTH);
    assign empty = (num_used_current == 0);
   
    // dispatch can allocate when not full
    assign alloc_ready_o = !full && !recover_i;
    // checkpoint outputs (what you snapshot at branch dispatch)
    assign chkpt_tail_o = tail_current;
    assign chkpt_used_count_o  = num_used_current;
    assign alloc_rob_index_o = tail_current;
   
    assign commit_rob_index_o = head_current;
   
    // internal control for allocation
    logic       do_alloc;
    rob_entry_t alloc_entry;
   
    logic do_commit;//
   
    function automatic logic is_younger(
        input logic [PTR_W-1:0] idx,
        input logic [PTR_W-1:0] head,
        input logic [PTR_W-1:0] tail
    );
    if (head <= tail)
        return (idx >= tail) || (idx < head); // younger than tail
    else
        return (idx >= tail) && (idx < head);
    endfunction

    // ------------------------------------------------------------
    // Combinational next-state logic (pointers & count)
    // ------------------------------------------------------------
    always_comb begin
        // default hold
        head_next      = head_current;
        tail_next      = tail_current;
        num_used_next  = num_used_current;

        // default allocation control
        do_alloc       = 1'b0;
        alloc_entry    = '0;

        // allocation
        if (!recover_i && alloc_valid_i && alloc_ready_o) begin
            do_alloc = 1'b1;

            alloc_entry.valid      = 1'b1;
            alloc_entry.completed       = 1'b0;  // in-flight
            alloc_entry.has_dest   = alloc_has_dest_i;
            alloc_entry.arch_rd    = alloc_arch_rd_i;
            alloc_entry.dest_preg  = alloc_dest_preg_i;
            alloc_entry.old_preg   = alloc_old_preg_i;
            alloc_entry.is_branch  = alloc_is_branch_i;
            alloc_entry.pc         = alloc_pc_i;

            tail_next     = tail_current + 1'b1; // wraps by truncation
            num_used_next = num_used_current + 1'b1;
        end
        commit_valid_o = rob[head_current].valid && rob[head_current].completed;
        commit_entry_o = rob[head_current];
       
        do_commit = commit_valid_o && commit_ready_i;
        if (do_commit) begin
            head_next     = head_current + 1;
            num_used_next = num_used_current - 1;
        end    
       
    end

    // ------------------------------------------------------------
    // Sequential state updates + recovery handling
    // ------------------------------------------------------------
    integer i;
    always_ff @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            head_current     <= '0;
            tail_current     <= '0;
            num_used_current <= '0;

            // clear all ROB entries
            for (i = 0; i < DEPTH; i++) begin
                rob[i].valid     <= 1'b0;
                rob[i].completed      <= 1'b0;
                rob[i].has_dest  <= 1'b0;
                rob[i].arch_rd   <= '0;
                rob[i].dest_preg <= '0;
                rob[i].old_preg  <= '0;
                rob[i].is_branch <= 1'b0;
                rob[i].pc        <= '0;
            end
        end
        else if (recover_i) begin
            // === RECOVERY POINTER BEHAVIOR ===
            // Restore tail & used count from checkpoint
            tail_current     <= recover_tail_i;
            num_used_current <= recover_used_count_i;
            // invalidate all entries younger than recover_tail_i
            for (i = 0; i < DEPTH; i++) begin
                if (is_younger(logic'(i[PTR_W-1:0]), head_current, recover_tail_i))
                  rob[i].valid <= 1'b0;
            end
        end
        else begin
            // normal operation
            head_current     <= head_next;
            tail_current     <= tail_next;
            num_used_current <= num_used_next;

            if (do_commit)
                rob[head_current].valid <= 1'b0;

            // perform allocation write
            if (do_alloc) begin
                rob[tail_current] <= alloc_entry;
            end
            if (complete_valid_i) begin //update completion status
                rob[complete_rob_index_i].completed <= 1'b1;
            end
        end
    end

endmodule