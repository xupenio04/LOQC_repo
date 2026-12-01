`default_nettype none
// `timescale 1ns / 1ps

// `define OP_COMPUTE 1'b0
// `define OP_MEASURE 1'b1

// `define GATE_H    3'd0
// `define GATE_X    3'd1
// `define GATE_Z    3'd2
// `define GATE_CNOT 3'd3
// `define GATE_HX   3'd4
// `define GATE_XH   3'd5
// `define GATE_ZX   3'd6

// `define NUM_QUBITS 2
// `define PROG_DEPTH 4
// `define MEM_DEPTH  16

// module quantum_emulator (
//     input  wire                       clk,
//     input  wire                       rst,
//     input  wire                       en,             
//     input  wire [`NUM_QUBITS-1:0]     qubit_index,
//     output wire [15:0]                state_out [0:2**`NUM_QUBITS-1],
//     output reg                        measurement_result, 
//     output reg                        measurement_valid,
//     output reg                        done
// );

//     localparam DIM = 2**`NUM_QUBITS;

//     localparam [15:0] STATE_ZERO_REAL = 16'h7F00;  
//     localparam [15:0] STATE_ZERO_ZERO = 16'h0000;

//     localparam FSM_IDLE     = 3'd0,
//            FSM_PREPARE  = 3'd1,   
//            FSM_COMPUTE  = 3'd2,
//            FSM_MEASURE  = 3'd3,
//            FSM_STORE    = 3'd4,
//            FSM_DONE     = 3'd5;
//     reg [2:0] state_fsm, next_fsm;

//     reg  [$clog2(`PROG_DEPTH)-1:0] pc;
//     reg  [$clog2(`MEM_DEPTH)-1:0]  mem_ptr;
//     reg  [4:0]                     instr_reg;
//     reg  [15:0]                    current_state [DIM-1:0];

//     wire [4:0]  instr_word;              
//     wire        op_code = instr_reg[4];
//     wire [2:0]  gate_id = instr_reg[3:1];

//     wire [15:0] gate_matrix [DIM-1:0][DIM-1:0];

//     wire [15:0] ns_state_out [DIM-1:0];
//     reg         ns_enable;

//     wire  [15:0] qp_state_out [DIM-1:0];
//     reg         qp_en;

//     reg  sm_we, gm_we;
//     wire [15:0] sm_rdata [DIM-1:0];
//     wire [15:0] gm_rdata [DIM-1:0][DIM-1:0];

//     reg  [15:0] exec_result [DIM-1:0];

//     reg full_quantum_state_memory;  
//     reg full_quantum_gate_memory;

    
//     instruction_memory #(
//         .ADDR_WIDTH ($clog2(`PROG_DEPTH)),
//         .INSTR_WIDTH(5),
//         .DEPTH      (`PROG_DEPTH)
//     ) instr_mem_inst (
//         .clk        (clk),
//         .addr       (pc),
//         .instruction(instr_word)
//     );

//     gate_rom gate_rom_inst (
//         .gate_id (gate_id),
//         .gate_out(gate_matrix)
//     );

//     new_state_complete new_state_inst (
//         .unitary_matrix(gate_matrix),
//         .state_in      (current_state),
//         .state_out     (ns_state_out)
//     );

//     quantum_pipeline qp_inst (
//         .clk        (clk),
//         .rst        (rst),
//         .en         (qp_en),         
//         .state_in   (current_state),
//         .qubit_index(qubit_index),    
//         .state_out  (qp_state_out)
//     );

//     quantum_state_memory state_mem_inst (
//         .clk      (clk),
//         .rst      (rst),
//         .write_en (sm_we),
//         .state_in (exec_result),
//         .read_addr(mem_ptr),
//         .state_out(sm_rdata),
//         .write_ptr(),
//         .full     (full_quantum_state_memory)
//     );

//     quantum_gate_memory gate_mem_inst (
//         .clk      (clk),
//         .rst      (rst),
//         .write_en (gm_we),
//         .gate_in  (gate_matrix),
//         .read_addr(mem_ptr),
//         .gate_out (gm_rdata),
//         .write_ptr(),
//         .full     (full_quantum_gate_memory)
//     );

   
//     always @(posedge clk or posedge rst) begin
//         if (rst) state_fsm <= FSM_IDLE;
//         else     state_fsm <= next_fsm;
//     end

   
//     always @(*) begin
//         next_fsm = state_fsm;
//         case (state_fsm)
//             FSM_IDLE:     if (en)             next_fsm = FSM_PREFETCH; 
//             FSM_PREFETCH:                     next_fsm = FSM_FETCH;    
//             FSM_FETCH:                        next_fsm = FSM_EXEC;
//             FSM_EXEC:                         next_fsm = FSM_STORE;
//             FSM_STORE: begin
//                 if (pc == `PROG_DEPTH - 1)    next_fsm = FSM_DONE;
//                 else                          next_fsm = FSM_PREFETCH;
//             end
//             FSM_DONE:  if (!en)               next_fsm = FSM_IDLE;
//             default:                          next_fsm = FSM_IDLE;
//         endcase
//     end
   
//     integer k;

//     always @(posedge clk or posedge rst) begin
//         if (rst) begin
//             pc                 <= 0;
//             mem_ptr            <= 0;
//             instr_reg          <= 5'b0;
//             sm_we              <= 1'b0;
//             gm_we              <= 1'b0;
//             ns_enable          <= 1'b0;
//             qp_en              <= 1'b0;
//             measurement_result <= 1'b0;   
//             measurement_valid  <= 1'b0;
//             done               <= 1'b0;
//             current_state[0]   <= STATE_ZERO_REAL;
//             current_state[1]   <= STATE_ZERO_ZERO;
//             current_state[2]   <= STATE_ZERO_ZERO;
//             current_state[3]   <= STATE_ZERO_ZERO;
//             for (k = 0; k < DIM; k = k + 1)
//                 exec_result[k] <= 16'h0000;
//         end else begin
//             sm_we             <= 1'b0;
//             gm_we             <= 1'b0;
//             ns_enable         <= 1'b0;
//             qp_en             <= 1'b0;
//             measurement_valid <= 1'b0;
//             done              <= 1'b0;

//             case (state_fsm)
//                 FSM_FETCH: begin
//                     instr_reg <= instr_word;
//                 end

//                 FSM_EXEC: begin
//                     if (op_code == `OP_COMPUTE) begin
//                         for (k = 0; k < DIM; k = k + 1)
//                             exec_result[k] <= ns_state_out[k];
//                     end else begin
//                         qp_en <= 1'b1;
//                         for (k = 0; k < DIM; k = k + 1)
//                             exec_result[k] <= qp_state_out[k];
//                         measurement_result <= qp_state_out[0][15];
//                         measurement_valid  <= 1'b1;
//                     end
//                 end

//                 FSM_STORE: begin
//                     for (k = 0; k < DIM; k = k + 1)
//                         current_state[k] <= exec_result[k];
//                     sm_we <= 1'b1;
//                     gm_we <= 1'b1;
//                     if (mem_ptr < `MEM_DEPTH - 1)
//                         mem_ptr <= mem_ptr + 1;
//                     if (pc < `PROG_DEPTH - 1)
//                         pc <= pc + 1;
//                 end

//                 FSM_DONE: begin
//                     done <= 1'b1;
//                 end

//                 default: ;
//             endcase
//         end
//     end

//     assign state_out[0] = current_state[0];
//     assign state_out[1] = current_state[1];
//     assign state_out[2] = current_state[2];
//     assign state_out[3] = current_state[3];

// endmodule
