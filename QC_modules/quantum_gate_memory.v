module quantum_gate_memory #(
    parameter NUM_QUBITS = 3,
    parameter MEM_DEPTH  = 16
)(
    input  wire clk,
    input  wire rst,
    input  wire write_en,
    input  wire [15:0] gate_in  [2**NUM_QUBITS-1:0][2**NUM_QUBITS-1:0],
    input  wire [$clog2(MEM_DEPTH)-1:0] read_addr,
    output reg  [15:0] gate_out [2**NUM_QUBITS-1:0][2**NUM_QUBITS-1:0],
    output reg  [$clog2(MEM_DEPTH)-1:0] write_ptr,
    output reg  full
);

    localparam DIM = 2**NUM_QUBITS;

    reg [15:0] mem [0:MEM_DEPTH-1][0:DIM-1][0:DIM-1];

    integer r, c, s;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            write_ptr <= 0;
            full      <= 0;
            for (s = 0; s < MEM_DEPTH; s = s + 1)
                for (r = 0; r < DIM; r = r + 1)
                    for (c = 0; c < DIM; c = c + 1)
                        mem[s][r][c] <= 16'h0;
        end
        else if (write_en && !full) begin
            for (r = 0; r < DIM; r = r + 1)
                for (c = 0; c < DIM; c = c + 1)
                    mem[write_ptr][r][c] <= gate_in[r][c];

            if (write_ptr == MEM_DEPTH - 1)
                full <= 1;
            else
                write_ptr <= write_ptr + 1;
        end
    end

    always @(*) begin
        for (r = 0; r < DIM; r = r + 1)
            for (c = 0; c < DIM; c = c + 1)
                gate_out[r][c] = mem[read_addr][r][c];
    end

endmodule