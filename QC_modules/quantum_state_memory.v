module quantum_state_memory #(
    parameter NUM_QUBITS = 3,
    parameter MEM_DEPTH  = 16
)(
    input  wire clk,
    input  wire rst,
    input  wire write_en,
    input  wire [15:0] state_in [0:2**NUM_QUBITS-1],
    input  wire [$clog2(MEM_DEPTH)-1:0] read_addr,
    output reg  [15:0] state_out [0:2**NUM_QUBITS-1],
    output reg  [$clog2(MEM_DEPTH)-1:0] write_ptr,
    output reg  full
);

    localparam DIM = 2**NUM_QUBITS;  

    reg [15:0] mem [0:MEM_DEPTH-1][0:DIM-1];

    integer s, i;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            write_ptr <= 0;
            full      <= 0;
            for (s = 0; s < MEM_DEPTH; s = s + 1)
                for (i = 0; i < DIM; i = i + 1)
                    mem[s][i] <= 16'h0;
        end
        else if (write_en && !full) begin
            for (i = 0; i < DIM; i = i + 1)
                mem[write_ptr][i] <= state_in[i];

            if (write_ptr == MEM_DEPTH - 1)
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