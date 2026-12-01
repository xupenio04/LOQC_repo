`default_nettype none
`timescale 1ns / 1ps

`define OP_COMPUTE 1'b0
`define OP_MEASURE 1'b1

`define GATE_H       3'd0  // H ⊗ I ⊗ I (Hadamard no q2)
`define GATE_X       3'd1  // I ⊗ I ⊗ X (Pauli-X no q0)
`define GATE_Z       3'd2  // I ⊗ I ⊗ Z (Pauli-Z no q0)
`define GATE_CNOT21  3'd3  // CNOT (controle = q2, alvo = q1)
`define GATE_CNOT10  3'd4  // CNOT (controle = q1, alvo = q0)
`define GATE_TOFFOLI 3'd5  // CCNOT / Toffoli (controles = q2, q1; alvo = q0)
`define GATE_H_ALL   3'd6  // H ⊗ H ⊗ H (Superposição uniforme nos 3 qubits)
`define GATE_IHI     3'd7  // I ⊗ H ⊗ I (Hadamard no qubit do meio q1)


`define NUM_QUBITS 3
`define PROG_DEPTH 3
`define MEM_DEPTH  16

module quantum_emulator (
    input  wire                       clk,
    input  wire                       rst,
    input  wire                       en,
    input  wire [`NUM_QUBITS-1:0]     qubit_index, // Usado como fallback ou override se desejar
    output wire [15:0]                state_out [0:2**`NUM_QUBITS-1],
    output reg                        measurement_result,
    output reg                        measurement_valid,
    output reg                        done
);

    localparam DIM = 2**`NUM_QUBITS; // 8 estados (|000> a |111>)

    // Formato {real[7:0], imag[7:0]} em ponto fixo Q1.7
    localparam [15:0] STATE_ZERO_REAL = 16'h7F00; // +1.0 + 0.0i
    localparam [15:0] STATE_ZERO_ZERO = 16'h0000; //  0.0 + 0.0i

    localparam FSM_IDLE     = 3'd0,
               FSM_PREPARE  = 3'd1,
               FSM_COMPUTE  = 3'd2,
               FSM_MEASURE  = 3'd3,
               FSM_STORE    = 3'd4,
               FSM_DONE     = 3'd5;

    reg [2:0] state_fsm, next_fsm;

    reg  [$clog2(`PROG_DEPTH)-1:0] pc;
    reg  [$clog2(`MEM_DEPTH)-1:0]  mem_ptr;
    reg  [4:0]                     instr_reg;
    reg  [15:0]                    current_state [0:DIM-1];

    wire [4:0]             instr_word;
    wire                   op_code        = instr_word[4];
    wire [2:0]             gate_id        = instr_word[3:1];
    wire [`NUM_QUBITS-1:0] instr_qubit_id = instr_word[`NUM_QUBITS:1]; // Índice do qubit codificado na instrução

    wire [15:0] gate_matrix  [0:DIM-1][0:DIM-1];
    wire [15:0] ns_state_out [0:DIM-1];

    wire [15:0] qp_state_out [0:DIM-1];
    reg         qp_en;
    wire        meas_bit;

    reg         sm_we, gm_we;
    wire [15:0] sm_rdata [0:DIM-1];
    wire [15:0] gm_rdata [0:DIM-1][0:DIM-1];

    reg  [15:0] exec_result [0:DIM-1];

    wire full_quantum_state_memory;
    wire full_quantum_gate_memory;

    // ─── Instanciação dos Submódulos ──────────────────────────────────────
    instruction_memory #(
        .ADDR_WIDTH ($clog2(`PROG_DEPTH)),
        .INSTR_WIDTH(5),
        .DEPTH      (`PROG_DEPTH)
    ) instr_mem_inst (
        .clk        (clk),
        .addr       (pc),
        .instruction(instr_word)
    );

    gate_rom gate_rom_inst (
        .gate_id (gate_id),
        .gate_out(gate_matrix)
    );

    new_state_complete new_state_inst (
        .unitary_matrix(gate_matrix),
        .state_in      (current_state),
        .state_out     (ns_state_out)
    );

    quantum_pipeline qp_inst (
        .clk               (clk),
        .rst               (rst),
        .en                (qp_en),
        .state_in          (current_state),
        .qubit_index       (instr_qubit_id), // Mede o qubit especificado na própria instrução
        .state_out         (qp_state_out),
        .measurement_result(meas_bit)
    );

    quantum_state_memory state_mem_inst (
        .clk      (clk),
        .rst      (rst),
        .write_en (sm_we),
        .state_in (exec_result),
        .read_addr(mem_ptr),
        .state_out(sm_rdata),
        .write_ptr(),
        .full     (full_quantum_state_memory)
    );

    quantum_gate_memory gate_mem_inst (
        .clk      (clk),
        .rst      (rst),
        .write_en (gm_we),
        .gate_in  (gate_matrix),
        .read_addr(mem_ptr),
        .gate_out (gm_rdata),
        .write_ptr(),
        .full     (full_quantum_gate_memory)
    );

    // ─── Registradores de Estado da FSM ───────────────────────────────────
    always @(posedge clk or posedge rst) begin
        if (rst) state_fsm <= FSM_IDLE;
        else     state_fsm <= next_fsm;
    end

    // ─── Lógica de Próximo Estado ─────────────────────────────────────────
    always @(*) begin
        next_fsm = state_fsm;
        case (state_fsm)
            FSM_IDLE: begin
                if (en) next_fsm = FSM_PREPARE;
            end

            FSM_PREPARE: begin
                next_fsm = FSM_COMPUTE;
            end

            FSM_COMPUTE: begin
                if (op_code == `OP_MEASURE)
                    next_fsm = FSM_MEASURE;
                else
                    next_fsm = FSM_STORE;
            end

            FSM_STORE: begin
                if (pc == `PROG_DEPTH - 1)
                    next_fsm = FSM_DONE;
                else
                    next_fsm = FSM_PREPARE;
            end

            FSM_MEASURE: begin
                if (pc == `PROG_DEPTH - 1)
                    next_fsm = FSM_DONE;
                else
                    next_fsm = FSM_PREPARE;
            end

            FSM_DONE: begin
                if (!en) next_fsm = FSM_IDLE;
            end

            default: next_fsm = FSM_IDLE;
        endcase
    end

    // ─── Lógica de Saída e Datapath ───────────────────────────────────────
    integer k;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pc                 <= 0;
            mem_ptr            <= 0;
            instr_reg          <= 0;
            sm_we              <= 1'b0;
            gm_we              <= 1'b0;
            qp_en              <= 1'b0;
            done               <= 1'b0;
            measurement_valid  <= 1'b0;
            measurement_result <= 1'b0;
            current_state[0]   <= STATE_ZERO_REAL;
            for (k = 1; k < DIM; k = k + 1) begin
                current_state[k] <= STATE_ZERO_ZERO;
            end
            for (k = 0; k < DIM; k = k + 1) begin
                exec_result[k]   <= STATE_ZERO_ZERO;
            end
        end else begin
            sm_we             <= 1'b0;
            gm_we             <= 1'b0;
            qp_en             <= 1'b0;
            done              <= 1'b0;
            measurement_valid <= 1'b0;

            case (state_fsm)
                FSM_IDLE: begin
                    pc               <= 0;
                    mem_ptr          <= 0;
                    current_state[0] <= STATE_ZERO_REAL;
                    for (k = 1; k < DIM; k = k + 1) begin
                        current_state[k] <= STATE_ZERO_ZERO;
                    end
                end

                FSM_PREPARE: begin
                    // Aguarda leitura da instruction_memory
                end

                FSM_COMPUTE: begin
                    instr_reg <= instr_word;
                    if (op_code == `OP_COMPUTE) begin
                        for (k = 0; k < DIM; k = k + 1) begin
                            exec_result[k] <= ns_state_out[k];
                        end
                    end else if (op_code == `OP_MEASURE) begin
                        qp_en <= 1'b1;
                    end
                end

                FSM_STORE: begin
                    if (!full_quantum_state_memory) sm_we <= 1'b1;
                    if (!full_quantum_gate_memory)  gm_we <= 1'b1;

                    for (k = 0; k < DIM; k = k + 1) begin
                        current_state[k] <= exec_result[k];
                    end

                    mem_ptr <= mem_ptr + 1'b1;
                    pc      <= pc + 1'b1;
                end

                FSM_MEASURE: begin
                    measurement_result <= meas_bit;
                    measurement_valid  <= 1'b1;
                    for (k = 0; k < DIM; k = k + 1) begin
                        current_state[k] <= qp_state_out[k];
                    end
                    pc <= pc + 1'b1;
                end

                FSM_DONE: begin
                    done <= 1'b1;
                end

                default: ;
            endcase
        end
    end

    // ─── Saída Contínua do Estado Quântico ────────────────────────────────
    genvar i;
    generate
        for (i = 0; i < DIM; i = i + 1) begin : state_output
            assign state_out[i] = current_state[i];
        end
    endgenerate

endmodule


module gate_rom (
    input  wire [2:0]  gate_id,
    output reg  [15:0] gate_out [0:7][0:7]
);
    localparam [15:0] PH   = 16'h5A00; // +1/sqrt(2) ≈ +90/128
    localparam [15:0] NH   = 16'hA600; // -1/sqrt(2) ≈ -90/128
    localparam [15:0] P3H  = 16'h2D00; // +1/(2*sqrt(2)) ≈ +45/128 (para H⊗H⊗H)
    localparam [15:0] N3H  = 16'hD300; // -1/(2*sqrt(2)) ≈ -45/128 (para H⊗H⊗H)
    localparam [15:0] ZERO = 16'h0000; //  0.0
    localparam [15:0] P1   = 16'h7F00; // +1.0 ≈ +127/128
    localparam [15:0] N1   = 16'h8100; // -1.0 ≈ -127/128

    integer r, c;
    reg [2:0] dot_bits;

    always @(*) begin
        // Padrão: Matriz Identidade 8x8 (I ⊗ I ⊗ I)
        for (r = 0; r < 8; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin
                gate_out[r][c] = (r == c) ? P1 : ZERO;
            end
        end

        case (gate_id)
            // H ⊗ I ⊗ I (Hadamard no qubit mais significativo q2)
            `GATE_H: begin
                for (r = 0; r < 8; r = r + 1)
                    for (c = 0; c < 8; c = c + 1)
                        gate_out[r][c] = ZERO;

                for (r = 0; r < 4; r = r + 1) begin
                    gate_out[r][r]     = PH;
                    gate_out[r][r+4]   = PH;
                    gate_out[r+4][r]   = PH;
                    gate_out[r+4][r+4] = NH;
                end
            end

            // I ⊗ I ⊗ X (Pauli-X no qubit menos significativo q0)
            `GATE_X: begin
                for (r = 0; r < 8; r = r + 1)
                    for (c = 0; c < 8; c = c + 1)
                        gate_out[r][c] = (c == (r ^ 3'b001)) ? P1 : ZERO;
            end

            // I ⊗ I ⊗ Z (Pauli-Z no qubit menos significativo q0)
            `GATE_Z: begin
                for (r = 0; r < 8; r = r + 1) begin
                    gate_out[r][r] = r[0] ? N1 : P1;
                end
            end

            // CNOT (Controle = q2, Alvo = q1) -> troca |10x> <-> |11x>
            `GATE_CNOT21: begin
                gate_out[4][4] = ZERO; gate_out[4][6] = P1;
                gate_out[6][6] = ZERO; gate_out[6][4] = P1;
                gate_out[5][5] = ZERO; gate_out[5][7] = P1;
                gate_out[7][7] = ZERO; gate_out[7][5] = P1;
            end

            // CNOT (Controle = q1, Alvo = q0) -> troca |x10> <-> |x11>
            `GATE_CNOT10: begin
                gate_out[2][2] = ZERO; gate_out[2][3] = P1;
                gate_out[3][3] = ZERO; gate_out[3][2] = P1;
                gate_out[6][6] = ZERO; gate_out[6][7] = P1;
                gate_out[7][7] = ZERO; gate_out[7][6] = P1;
            end

            // Toffoli / CCNOT (Controles = q2 e q1, Alvo = q0) -> troca |110> <-> |111>
            `GATE_TOFFOLI: begin
                gate_out[6][6] = ZERO; gate_out[6][7] = P1;
                gate_out[7][7] = ZERO; gate_out[7][6] = P1;
            end

            // H ⊗ H ⊗ H (Transformada de Walsh-Hadamard nos 3 qubits)
            `GATE_H_ALL: begin
                for (r = 0; r < 8; r = r + 1) begin
                    for (c = 0; c < 8; c = c + 1) begin
                        dot_bits = r[2:0] & c[2:0];
                        // Sinal negativo se a paridade de (r & c) for ímpar
                        gate_out[r][c] = (dot_bits[2] ^ dot_bits[1] ^ dot_bits[0]) ? N3H : P3H;
                    end
                end
            end


            // I ⊗ H ⊗ I (Hadamard no qubit do meio q1 - Matriz exata da Eq. 2 do artigo)
            `GATE_IHI: begin
                for (r = 0; r < 8; r = r + 1)
                    for (c = 0; c < 8; c = c + 1)
                        gate_out[r][c] = ZERO;

                // Bloco superior (q2 = 0)
                gate_out[0][0] = PH; gate_out[0][2] = PH;
                gate_out[1][1] = PH; gate_out[1][3] = PH;
                gate_out[2][0] = PH; gate_out[2][2] = NH;
                gate_out[3][1] = PH; gate_out[3][3] = NH;

                // Bloco inferior (q2 = 1)
                gate_out[4][4] = PH; gate_out[4][6] = PH;
                gate_out[5][5] = PH; gate_out[5][7] = PH;
                gate_out[6][4] = PH; gate_out[6][6] = NH;
                gate_out[7][5] = PH; gate_out[7][7] = NH;
            end

            default: ;
        endcase
    end
endmodule


// =========================================================================
// Memória de Instruções (Programa de Exemplo: Estado GHZ + Toffoli + Medições)
// =========================================================================
// module instruction_memory #(
//     parameter ADDR_WIDTH  = 3,
//     parameter INSTR_WIDTH = 5,
//     parameter DEPTH       = 8
// )(
//     input  wire                   clk,
//     input  wire [ADDR_WIDTH-1:0]  addr,
//     output reg  [INSTR_WIDTH-1:0] instruction
// );

//     reg [INSTR_WIDTH-1:0] mem [0:DEPTH-1];

//     initial begin
//         // Cria o estado emaranhado GHZ: (|000> + |111>) / sqrt(2)
//         mem[0] = {`OP_COMPUTE, `GATE_H,       1'b0}; // PC=0: H(q2)       -> |000> + |100>
//         mem[1] = {`OP_COMPUTE, `GATE_CNOT21,  1'b0}; // PC=1: CNOT(q2,q1) -> |000> + |110>
//         mem[2] = {`OP_COMPUTE, `GATE_TOFFOLI, 1'b0}; // PC=2: CCNOT       -> |000> + |111> (Estado GHZ)
//         mem[3] = {`OP_COMPUTE, `GATE_Z,       1'b0}; // PC=3: Z(q0)       -> |000> - |111>
        
//         // Medições sequenciais nos 3 qubits (no estado GHZ, medir 1 qubit colapsa todos!)
//         mem[4] = {`OP_MEASURE, 3'd2,          1'b0}; // PC=4: MEASURE q2 (bits [3:1] = 2)
//         mem[5] = {`OP_MEASURE, 3'd1,          1'b0}; // PC=5: MEASURE q1 (bits [3:1] = 1)
//         mem[6] = {`OP_MEASURE, 3'd0,          1'b0}; // PC=6: MEASURE q0 (bits [3:1] = 0)
//         mem[7] = {`OP_COMPUTE, `GATE_X,       1'b0}; // PC=7: X(q0) após o colapso
//     end

//     always @(posedge clk) begin
//         instruction <= mem[addr];
//     end

// endmodule

module instruction_memory #(
    parameter ADDR_WIDTH  = 2,
    parameter INSTR_WIDTH = 5,
    parameter DEPTH       = 3
)(
    input  wire                   clk,
    input  wire [ADDR_WIDTH-1:0]  addr,
    output reg  [INSTR_WIDTH-1:0] instruction
);

    reg [INSTR_WIDTH-1:0] mem [0:DEPTH-1];

    initial begin
        // Sequência exata das Seções 6.4 (Eq. 1-2) e 6.5 (Fig. 3) do artigo:
        mem[0] = {`OP_COMPUTE, `GATE_IHI,    1'b0}; // PC=0: |000> -> 1/sqrt(2)(|000> + |010>)
        mem[1] = {`OP_COMPUTE, `GATE_CNOT10, 1'b0}; // PC=1: -> 1/sqrt(2)(|000> + |011>)
        mem[2] = {`OP_MEASURE, 3'd0,         1'b0}; // PC=2: Mede qubit 0 (index 0, Fig. 3)
    end

    always @(posedge clk) begin
        instruction <= mem[addr];
    end

endmodule

module quantum_state_memory(
    input  wire clk,
    input  wire rst,
    input  wire write_en,
    input  wire [15:0] state_in [2**`NUM_QUBITS-1:0],
    input  wire [$clog2(`MEM_DEPTH)-1:0] read_addr,
    output reg  [15:0] state_out [2**`NUM_QUBITS-1:0],
    output reg  [$clog2(`MEM_DEPTH)-1:0] write_ptr,
    output reg  full
);

    localparam DIM = 2**`NUM_QUBITS;  

    reg [15:0] mem [`MEM_DEPTH-1:0][DIM-1:0];

    integer s, i;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            write_ptr <= 0;
            full      <= 0;
            for (s = 0; s < `MEM_DEPTH; s = s + 1)
                for (i = 0; i < DIM; i = i + 1)
                    mem[s][i] <= 16'h0;
        end
        else if (write_en && !full) begin
            for (i = 0; i < DIM; i = i + 1)
                mem[write_ptr][i] <= state_in[i];

            if (write_ptr == `MEM_DEPTH - 1)
                full <= 1;
            else
                write_ptr <= write_ptr + 1;
        end
    end

    always @(*) begin
        for (i = 0; i < DIM; i = i + 1)
            state_out[i] = mem[read_addr][i];
    end

endmodule


module quantum_gate_memory (
    input  wire clk,
    input  wire rst,
    input  wire write_en,
    input  wire [15:0] gate_in  [2**`NUM_QUBITS-1:0][2**`NUM_QUBITS-1:0],
    input  wire [$clog2(`MEM_DEPTH)-1:0] read_addr,
    output reg  [15:0] gate_out [2**`NUM_QUBITS-1:0][2**`NUM_QUBITS-1:0],
    output reg  [$clog2(`MEM_DEPTH)-1:0] write_ptr,
    output reg  full
);

    localparam DIM = 2**`NUM_QUBITS;

    reg [15:0] mem [`MEM_DEPTH-1:0][DIM-1:0][DIM-1:0];

    integer r, c, s;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            write_ptr <= 0;
            full      <= 0;
            for (s = 0; s < `MEM_DEPTH; s = s + 1)
                for (r = 0; r < DIM; r = r + 1)
                    for (c = 0; c < DIM; c = c + 1)
                        mem[s][r][c] <= 16'h0;
        end
        else if (write_en && !full) begin
            for (r = 0; r < DIM; r = r + 1)
                for (c = 0; c < DIM; c = c + 1)
                    mem[write_ptr][r][c] <= gate_in[r][c];

            if (write_ptr == `MEM_DEPTH - 1)
                full <= 1;
            else
                write_ptr <= write_ptr + 1;
        end
    end


    genvar gr, gc;
    generate
        for (gr = 0; gr < DIM; gr = gr + 1) begin : rd_row
            for (gc = 0; gc < DIM; gc = gc + 1) begin : rd_col
                assign gate_out[gr][gc] = mem[read_addr][gr][gc];
            end
        end
    endgenerate

endmodule



module new_state_complete
(
    input wire  [15:0] unitary_matrix [0:2**`NUM_QUBITS-1][0:2**`NUM_QUBITS-1],
    input wire  [15:0] state_in[0:2**`NUM_QUBITS-1],
    output wire  [15:0] state_out[0:2**`NUM_QUBITS-1] 
);

new_state  new_state_inst (
    .unitary_matrix(unitary_matrix),
    .state_in(state_in),
    .state_out_normalized(state_out)
);


endmodule


module new_state (
    input wire  [15:0] unitary_matrix [0:2**`NUM_QUBITS-1][0:2**`NUM_QUBITS-1],
    input wire  [15:0] state_in[0:2**`NUM_QUBITS-1],
    output wire [15:0] state_out_normalized[0:2**`NUM_QUBITS-1] 
);

    genvar i, j;

    wire signed [7:0] mult_real [0:2**`NUM_QUBITS-1][0:2**`NUM_QUBITS-1];
    wire signed [7:0] mult_imag [0:2**`NUM_QUBITS-1][0:2**`NUM_QUBITS-1];
    wire [15:0] state_out [0:2**`NUM_QUBITS-1];

    generate
        for (i = 0; i < 2**`NUM_QUBITS; i = i + 1) begin : row_loop
            for (j = 0; j < 2**`NUM_QUBITS; j = j + 1) begin : col_loop
                complex_mult complex_mult_inst (
                    .a_real(unitary_matrix[i][j][15:8]),
                    .a_imag(unitary_matrix[i][j][7:0]),
                    .b_real(state_in[j][15:8]),
                    .b_imag(state_in[j][7:0]),
                    .res_real(mult_real[i][j]),
                    .res_imag(mult_imag[i][j])
                );
            end
        end

        for (i = 0; i < 2**`NUM_QUBITS; i = i + 1) begin : output_loop

            if (2**`NUM_QUBITS == 1) begin
                // Apenas 1 qubit: sem soma, passa direto
                assign state_out[i] = {mult_real[i][0], mult_imag[i][0]};

            end else if (2**`NUM_QUBITS == 2) begin
                // FIX: soma em [8:0] para acomodar 127+127=254 sem overflow,
                //      seguida de saturação para [-128, 127] antes de empacotar
                wire signed [8:0] row_sum_real, row_sum_imag;

                // Extensão de sinal explícita antes de somar
                assign row_sum_real = {mult_real[i][0][7], mult_real[i][0]}
                                    + {mult_real[i][1][7], mult_real[i][1]};
                assign row_sum_imag = {mult_imag[i][0][7], mult_imag[i][0]}
                                    + {mult_imag[i][1][7], mult_imag[i][1]};

                // Saturação: se a soma saiu de [-128,127], fixa nos extremos
                wire signed [7:0] sat_real, sat_imag;
                assign sat_real = (row_sum_real > 9'sh07F) ?  8'sh7F :
                                  (row_sum_real < -9'sh080) ? -8'sh80 :
                                   row_sum_real[7:0];
                assign sat_imag = (row_sum_imag > 9'sh07F) ?  8'sh7F :
                                  (row_sum_imag < -9'sh080) ? -8'sh80 :
                                   row_sum_imag[7:0];

                assign state_out[i] = {sat_real, sat_imag};

            end else begin
                localparam CHAIN_W = 8 + `NUM_QUBITS;

               wire signed [CHAIN_W-1:0] temp_sum_real [0:2**`NUM_QUBITS-1];
               wire signed [CHAIN_W-1:0] temp_sum_imag [0:2**`NUM_QUBITS-1];
            
                assign temp_sum_real[0] = {{`NUM_QUBITS{mult_real[i][0][7]}}, mult_real[i][0]};
                assign temp_sum_imag[0] = {{`NUM_QUBITS{mult_imag[i][0][7]}}, mult_imag[i][0]};
                for (j = 1; j < 2**`NUM_QUBITS; j = j + 1) begin : add_chain
                    assign temp_sum_real[j] = temp_sum_real[j-1]
                                            + {{`NUM_QUBITS{mult_real[i][j][7]}}, mult_real[i][j]};
                    assign temp_sum_imag[j] = temp_sum_imag[j-1]
                                            + {{`NUM_QUBITS{mult_imag[i][j][7]}}, mult_imag[i][j]};
                end

               
                wire signed [7:0] sat_real, sat_imag;
            
            assign sat_real = (temp_sum_real[2**`NUM_QUBITS-1] >  127) ?  8'sh7F :
                            (temp_sum_real[2**`NUM_QUBITS-1] < -128) ? -8'sh80 :
                            temp_sum_real[2**`NUM_QUBITS-1][7:0];

            assign sat_imag = (temp_sum_imag[2**`NUM_QUBITS-1] >  127) ?  8'sh7F :
                            (temp_sum_imag[2**`NUM_QUBITS-1] < -128) ? -8'sh80 :
                            temp_sum_imag[2**`NUM_QUBITS-1][7:0];

                assign state_out[i] = {sat_real, sat_imag};
            end
        end
    endgenerate

    normalized_state  norm_inst (
        .state_in(state_out),
        .state_out(state_out_normalized),
        .norm_out()
    );

endmodule

module complex_add (
    input signed [7:0] a_real, a_imag,
    input signed [7:0] b_real, b_imag,
    output signed [7:0] res_real, res_imag
);

    wire signed [7:0] sum_real;
    wire signed [7:0] sum_imag;

    assign sum_real = //(a_real[7] == 1'b1 && b_real[7] == 1'b1) ? ((~a_real +1'b1) + (~b_real + 1'b1))  :
               //(a_real[7] == 1'b1 && b_real[7] == 1'b0) ? ((~a_real +1'b1) + b_real) :
               //(a_real[7] == 1'b0 && b_real[7] == 1'b1) ? (a_real + (~b_real +1'b1)) :
               (a_real + b_real);
    assign sum_imag = //(a_imag[7] == 1'b1 && b_imag[7] == 1'b1) ? ((~a_imag +1'b1) + (~b_imag +1'b1))  :
               //(a_imag[7] == 1'b1 && b_imag[7] == 1'b0) ? ((~a_imag +1'b1) + b_imag) :
               //(a_imag[7] == 1'b0 && b_imag[7] == 1'b1) ? (a_imag + (~b_imag +1'b1)) :
               (a_imag + b_imag);

    assign res_real = sum_real;
    assign res_imag = sum_imag;

endmodule

module complex_mult (
    input  signed [7:0] a_real, a_imag,
    input  signed [7:0] b_real, b_imag,
    output signed [7:0] res_real, res_imag
);
   
    wire signed [15:0] ac = a_real * b_real;
    wire signed [15:0] bd = a_imag * b_imag;
    wire signed [15:0] ad = a_real * b_imag;
    wire signed [15:0] bc = a_imag * b_real;

    wire signed [15:0] real_full = ac - bd;
    wire signed [15:0] imag_full = ad + bc;

   
    assign res_real = round_sat7(real_full);
    assign res_imag = round_sat7(imag_full);

    function signed [7:0] round_sat7;
        input signed [15:0] x;
        reg signed [15:0] r;
        begin
           
            r = (x + 16'sh0040) >>> 7;
            if      (r >  127) round_sat7 =  8'sh7F;
            else if (r < -128) round_sat7 = -8'sh80;
            else               round_sat7 = r[7:0];
        end
    endfunction
endmodule

module sqrt_int_comb #(parameter WIDTH = 16) (
    input  wire [WIDTH-1:0] rad,   
    output wire [WIDTH-1:0] root,  
    output wire [WIDTH-1:0] rem    
);

    localparam ITER = WIDTH >> 1;  

   
    wire [WIDTH+1:0] ac   [0:ITER];
    wire [WIDTH-1:0] x    [0:ITER];
    wire [WIDTH-1:0] q    [0:ITER];

    
    assign ac[0] = {(WIDTH+2){1'b0}};
    assign x [0] = rad;          
    assign q [0] = {WIDTH{1'b0}};

    genvar k;
    generate
        for (k = 0; k < ITER; k = k + 1) begin : stage

           
            wire [WIDTH+1:0] ac_shifted;
            wire [WIDTH-1:0] x_shifted;

            assign {ac_shifted, x_shifted} = {ac[k][WIDTH-1:0], x[k], 2'b00};

            
            wire [WIDTH+1:0] test_res;
            assign test_res = ac_shifted - {q[k], 2'b01};

            assign ac[k+1] = test_res[WIDTH+1]          // underflow?
                             ? ac_shifted                 // sim → restaura
                             : test_res;                  // não → aceita

            assign q [k+1] = test_res[WIDTH+1]
                             ? {q[k][WIDTH-2:0], 1'b0}   // shift + 0
                             : {q[k][WIDTH-2:0], 1'b1};  // shift + 1

            assign x [k+1] = x_shifted;
        end
    endgenerate

    // Saídas: resultado do último estágio
    assign root = q [ITER];
    assign rem  = ac[ITER][WIDTH-1:2];  // bits superiores do acumulador final

endmodule


module normalized_state (
    input  wire [15:0] state_in  [0:2**`NUM_QUBITS-1],
    output wire [15:0] state_out [0:2**`NUM_QUBITS-1],
    output wire [15:0] norm_out
);

    localparam N_STATES = 2**`NUM_QUBITS;

    wire [15:0] norm_sq [0:N_STATES-1];

    genvar i;
    generate
        for (i = 0; i < N_STATES; i = i + 1) begin : gen_norm
            norm_complex norm_inst (
                .real_in      (state_in[i][15:8]),
                .imag_in      (state_in[i][7:0]),
                .norm_squared (norm_sq[i])
            );
        end
    endgenerate

    wire [31:0] norm_sum;
    wire [31:0] norm_sq_ext [0:N_STATES-1];

    genvar j;
    generate
        for (j = 0; j < N_STATES; j = j + 1) begin : gen_ext
            assign norm_sq_ext[j] = {16'b0, norm_sq[j]};  // zero-extend
        end
    endgenerate

    wire [31:0] partial_sum [0:N_STATES];
    assign partial_sum[0] = 32'b0;

    genvar j2;
    generate
        for (j2 = 0; j2 < N_STATES; j2 = j2 + 1) begin : gen_sum
            assign partial_sum[j2+1] = partial_sum[j2] + norm_sq_ext[j2];
        end
    endgenerate

    assign norm_sum = partial_sum[N_STATES];

    wire [31:0] norm_root;

    sqrt_int_comb #(.WIDTH(32)) sqrt_inst (
        .rad  (norm_sum),
        .root (norm_root),
        .rem  ()
    );

    assign norm_out = norm_root[15:0];

    genvar k;
    generate
        for (k = 0; k < N_STATES; k = k + 1) begin : gen_states

            wire signed [15:0] real_scaled;
            wire signed [15:0] imag_scaled;

            assign real_scaled = {{8{state_in[k][15]}}, state_in[k][15:8]} <<< 7;
            assign imag_scaled = {{8{state_in[k][7]}},  state_in[k][7:0]}  <<< 7;

            wire signed [15:0] real_div;
            wire signed [15:0] imag_div;

            assign real_div = (norm_root != 0)
                              ? (real_scaled / $signed({1'b0, norm_root[15:0]}))
                              : 16'sd0;
            assign imag_div = (norm_root != 0)
                              ? (imag_scaled / $signed({1'b0, norm_root[15:0]}))
                              : 16'sd0;

            // Saturação para [-128, 127]
            assign state_out[k][15:8] = (real_div >  127) ?  8'sd127 :
                                        (real_div < -128) ? -8'sd128 :
                                        real_div[7:0];

            assign state_out[k][7:0]  = (imag_div >  127) ?  8'sd127 :
                                        (imag_div < -128) ? -8'sd128 :
                                        imag_div[7:0];
        end
    endgenerate

endmodule


module quantum_pipeline (
    input  wire clk,
    input  wire rst,
    input  wire en,
    input  wire [15:0] state_in [0:2**`NUM_QUBITS-1],
    input  wire [`NUM_QUBITS-1:0] qubit_index,
    output wire [15:0] state_out [0:2**`NUM_QUBITS-1],
    output wire measurement_result   // NOVO: expõe o resultado real da medição
);

wire [7:0] random_number;
wire [15:0] prob_zero;
wire [15:0] prob_one;
// linha "wire measurement_result;" removida — agora é a própria porta acima


lfsr #(.LEN(8), .TAPS(8'b10111000)) lfsr_inst (
    .clk(clk),
    .rst(rst),
    .en(en),
    .seed(8'h1),  // valor inicial do LFSR
    .sreg(random_number)          // saída do LFSR (não conectada diretamente aqui)
);

probability_calculator  prob_calc_inst (
    .state_in(state_in),
    .qubit_index(qubit_index),
    .prob_zero(prob_zero),
    .prob_one(prob_one)
);

measurement_decision meas_dec_inst (
    .random_number(random_number),  // Conectar à saída do LFSR
    .probability(prob_zero),    // Conectar à saída do probability_calculator
    .measurement_result(measurement_result)
);

state_collapse  collapse_inst (
    .state_in(state_in),
    .qubit_index(qubit_index),
    .measurement_result(measurement_result),
    .state_out_normalized(state_out)
);


endmodule




module lfsr #(
    parameter LEN=8,                   // shift register length
    parameter TAPS=8'b10111000         // XOR taps
    ) (
    input  wire clk,                   // clock
    input  wire rst,                   // reset
    input  wire en,                    // enable
    input  wire [LEN-1:0] seed,        // seed (uses default seed if zero)
    output reg  [LEN-1:0] sreg         // lfsr output
    );

    always @(posedge clk) begin
        if (rst) begin
            if (seed != 0)
                sreg <= seed;
            else
                sreg <= {LEN{1'b1}};
        end
        else if (en) begin
            sreg <= {1'b0, sreg[LEN-1:1]} ^ (sreg[0] ? TAPS : {LEN{1'b0}});
        end
    end

endmodule

`timescale 1ns/1ps

module probability_calculator(
    input  wire [15:0]           state_in    [0:2**`NUM_QUBITS-1],
    input  wire [`NUM_QUBITS-1:0] qubit_index,
    output wire [15:0]           prob_zero,   // P(qubit = 0), escala Q8 (128 = 1.0)
    output wire [15:0]           prob_one     // P(qubit = 1), escala Q8 (128 = 1.0)
);

    localparam N_STATES = 2**`NUM_QUBITS;

    // ----------------------------------------------------------
    // Passo 1: calcula |state_i|² para cada estado
    // ----------------------------------------------------------
    wire [15:0] norm_sq [0:N_STATES-1];

    genvar i;
    generate
        for (i = 0; i < N_STATES; i = i + 1) begin : gen_norm
            norm_complex norm_inst (
                .real_in      (state_in[i][15:8]),
                .imag_in      (state_in[i][7:0]),
                .norm_squared (norm_sq[i])
            );
        end
    endgenerate

    
    wire [31:0] acc_zero [0:N_STATES];   // acumulador P(qubit=0)
    wire [31:0] acc_one  [0:N_STATES];   // acumulador P(qubit=1)

    assign acc_zero[0] = 32'b0;
    assign acc_one [0] = 32'b0;

    genvar j;
    generate
        for (j = 0; j < N_STATES; j = j + 1) begin : gen_acc

            // Verifica se o bit qubit_index do índice j está em 0 ou 1
            wire bit_val = (j >> qubit_index) & 1'b1;

            assign acc_zero[j+1] = acc_zero[j] + (bit_val == 1'b0 ? {16'b0, norm_sq[j]} : 32'b0);
            assign acc_one [j+1] = acc_one [j] + (bit_val == 1'b1 ? {16'b0, norm_sq[j]} : 32'b0);
        end
    endgenerate

    wire [31:0] total_zero = acc_zero[N_STATES];
    wire [31:0] total_one  = acc_one [N_STATES];

    // ----------------------------------------------------------
    // Passo 3: normaliza para escala Q8 (128 = probabilidade 1.0)
    // total_zero + total_one = ||ψ||² (soma total das normas²)
    // prob = total_X * 128 / (total_zero + total_one)
    // ----------------------------------------------------------
    wire [31:0] total_norm_sq = total_zero + total_one;

    // Evita divisão por zero
    assign prob_zero = (total_norm_sq != 0)
                       ? (total_zero * 128) / total_norm_sq
                       : 16'h0000;

    assign prob_one  = (total_norm_sq != 0)
                       ? (total_one  * 128) / total_norm_sq
                       : 16'h0000;

endmodule

module norm_complex(
    input signed [7:0] real_in,
    input signed [7:0] imag_in,
    output reg [15:0] norm_squared
);


    wire signed [15:0] mult;

   assign mult =
    (real_in == 8'b00000000 && imag_in == 8'b00000000) ? 16'b0 :
    (real_in == 8'b00000000 && imag_in != 8'b00000000 && imag_in[7]==1'b0) ? {{1'b0, imag_in}*{8'b0, imag_in}} :
    ((real_in == 8'b00000000 && imag_in != 8'b00000000 && imag_in[7]==1'b1)) ? {{1'b0, ~imag_in + 1'b1}*{8'b0, ~imag_in + 1'b1}} :
    (real_in != 8'b00000000 && imag_in == 8'b00000000 && real_in[7]==1'b0) ? {{1'b0, real_in}*{8'b0, real_in}}  :
    ((real_in != 8'b00000000 && imag_in == 8'b00000000 && real_in[7]==1'b1)) ? {{1'b0, ~real_in + 1'b1}*{8'b0, ~real_in + 1'b1}}  :
    (real_in[7] == 1'b0 && imag_in[7] == 1'b1) ? (({8'b0, real_in}*{8'b0, real_in}) + ({8'b0, ~imag_in + 1'b1}*{8'b0, ~imag_in + 1'b1})) :
    (real_in[7] == 1'b1 && imag_in[7] == 1'b0) ? (({8'b0, ~real_in + 1'b1}*{8'b0, ~real_in + 1'b1}) + ({8'b0, imag_in}*{8'b0, imag_in}))  :
    (real_in[7] == 1'b1 && imag_in[7] == 1'b1) ? (({8'b0, ~real_in + 1'b1}*{8'b0, ~real_in + 1'b1}) + ({8'b0, ~imag_in + 1'b1}*{8'b0, ~imag_in + 1'b1}))  :
    (({8'b0, real_in}*{8'b0, real_in}) + ({8'b0, imag_in}*{8'b0, imag_in})) ;


    assign norm_squared = mult ;

endmodule




module measurement_decision (
    input wire [7:0] random_number,
    input wire [15:0] probability,
    output wire measurement_result
);


    // Use apenas os 7 bits inferiores do LFSR (0 a 127) para comparar com a escala 0..128
assign measurement_result = ({9'b0, random_number[6:0]} < probability) ? 1'b0 : 1'b1;

    
endmodule

module state_collapse  (
    input  wire [15:0]           state_in  [0:2**`NUM_QUBITS-1],
    input  wire [`NUM_QUBITS-1:0] qubit_index,
    input  wire                  measurement_result,
    output wire [15:0]           state_out_normalized [0:2**`NUM_QUBITS-1]  
);

    localparam N_STATES = 2**`NUM_QUBITS;

    wire [15:0] state_out[0:N_STATES-1];  

    genvar i;
    generate
        for (i = 0; i < N_STATES; i = i + 1) begin : gen_collapse

            wire bit_val;
            assign bit_val = (i >> qubit_index) & 1'b1;

            assign state_out[i] = (bit_val == measurement_result)
                                  ? state_in[i]
                                  : 16'h0000;
        end
    endgenerate

    normalized_state  norm_inst (
        .state_in  (state_out),
        .state_out (state_out_normalized),
        .norm_out  ()  
    );

endmodule