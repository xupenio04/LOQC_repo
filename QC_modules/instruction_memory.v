module instruction_memory #(
    parameter ADDR_WIDTH  = 8,        
    parameter INSTR_WIDTH = 1,        
)(
    input  wire clk,
    input  wire [ADDR_WIDTH-1:0] addr,
    output reg  [INSTR_WIDTH-1:0] instruction
);
    
    reg [INSTR_WIDTH-1:0] mem [ADDR_WIDTH-1:0];

    
    initial begin
        mem[0] = OP_COMPUTE;
        mem[1] = OP_COMPUTE;
        mem[2] = OP_COMPUTE;
        mem[3] = OP_MEASURE; 
    end

    
    always @(posedge clk) begin
        instruction <= mem[addr];
    end
endmodule
