`timescale 1ns / 1ps
import buffer_pkgs::*;

module branch #(
    parameter type BE = branch_entry_t,
    parameter type BO = branch_out_t 
) (
    input  logic clk_i,
    input  logic reset_i,
    input  logic flush_i,
    
    // ===========================
    // Input ready-valid handshake
    // ===========================
    input  logic req_valid_i,    // ready-valid handshake (input)
    output logic req_ready_o,
    
    // ============================
    // Output ready-valid handshake
    // ============================
    output logic resp_valid_o,   // NEW
    input  logic resp_ready_i,   // NEW
    
    input  BE data_i,
    output BO data_o
);

    // -------------------------
    // Core branch control
    // -------------------------
    logic branch;
    logic jump;
    
    logic        branch_taken;   // output 0 only if rs1==rs2
    logic [31:0] rd_val;
    logic [31:0] dest_addr;
    logic [6:0]  rd_addr;
    logic [31:0] pc;
    logic took_branch; //whether branch was taken in decode. 1 if predicted taken, 0 if predicted not taken 
    assign took_branch = data_i.took_branch;
    logic mispredict; //whether a branch was mispredicted in decode
    logic [3:0] ROB_tag;
    
    BO branch_out_next;

    // -------------------------
    // Handshake / pipeline regs
    // -------------------------
    logic fire_in;               // NEW: input handshake fire
    logic fire_out;              // NEW: output handshake fire

    BO   data_q;                 // NEW: registered output payload
    logic resp_valid_q;          // NEW: registered output valid

    // NEW: connect regs to outputs
    assign data_o       = data_q;
    assign resp_valid_o = resp_valid_q;

    // NEW: handshake fires
    assign fire_in  = req_valid_i && req_ready_o;       // input side
    assign fire_out = resp_valid_q && resp_ready_i;     // output side

    // ==================================
    // Combinational: branch/jump logic + req_ready_o
    // ==================================
    always_comb begin
        branch = data_i.branch;
        jump   = data_i.jump;
        pc     = data_i.pc;
        
        // Defaults
        branch_taken      = 1'b0;
        rd_addr           = '0;
        rd_val            = 32'd0;
        dest_addr         = pc + 32'd4; // reasonable default: fall-through
        ROB_tag = data_i.ROB_tag;
        branch_out_next   = '0;         // zero entire struct first
        mispredict = 0;

        // NEW: input ready depends on output state and flush
        // Can accept new work if:
        //  - not flushing, and
        //  - either no pending result, or consumer is ready to take it
        req_ready_o = !flush_i && (!resp_valid_q || resp_ready_i);

        // Core functionality only cares about req_valid_i
        if (req_valid_i) begin
            if (branch) begin // BNE: no rd
                branch_taken = (data_i.rs1_val != data_i.rs2_val) ? 1'b1 : 1'b0;
                rd_addr      = '0;
                rd_val       = '0;
                ROB_tag = data_i.ROB_tag;
                if (branch_taken) begin
                    // dest = pc + imm
                    dest_addr = pc + data_i.imm_val;
                end else begin
                    // fall-through
                    dest_addr = pc + 32'd4;
                end
                mispredict = took_branch != branch_taken; //if predicted and actual branch results don't line up
            end else if (jump) begin // JALR: has rd
                branch_taken = 1'b1;
                rd_addr      = data_i.rd_addr;                 // rd addr
                rd_val       = pc + 32'd4;                     // link = pc+4
                dest_addr    = (data_i.rs1_val + data_i.imm_val) & ~32'd1; // aligned target
                ROB_tag = data_i.ROB_tag;
            end
        end
        
        // Build next-cycle output struct
        branch_out_next.rd_addr      = rd_addr;
        branch_out_next.rd_val       = rd_val;
        branch_out_next.dest_addr    = dest_addr;
        branch_out_next.branch_taken = branch_taken;
        branch_out_next.completed    = 1'b1;
        branch_out_next.mispredict = mispredict;
        branch_out_next.ROB_tag      = ROB_tag;

        // flush: produced result is marked not completed
        if (flush_i) begin
            branch_out_next.completed = 1'b0;
            // req_ready_o already accounts for flush_i
        end
    end
    
    // ==================================
    // 1-cycle latency + output handshake
    // ==================================
    always_ff @(posedge clk_i) begin 
        if (reset_i) begin
            data_q       <= '0;        // NEW
            resp_valid_q <= 1'b0;      // NEW
        end else if (flush_i) begin    // NEW: clear visible result on flush
            data_q       <= '0;
            resp_valid_q <= 1'b0;
        end else begin
            // If consumer accepts current result this cycle
            if (fire_out) begin        // NEW
                resp_valid_q <= 1'b0;
            end

            // If we accept a new request this cycle
            if (fire_in) begin         // NEW
                data_q       <= branch_out_next;
                resp_valid_q <= 1'b1;
            end
        end
    end
endmodule
