module measurement_decision (
    input wire [7:0] random_number,
    input wire [15:0] probability,
    output wire measurement_result
);


    assign measurement_result = (random_number < probability[7:0]) ? 1'b0 : 1'b1;

    
endmodule