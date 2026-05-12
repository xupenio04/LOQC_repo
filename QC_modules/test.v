`timescale 1ns/1ps


`timescale 1ns/1ps

module normalize_module(
    input wire clk,
    input wire start,
    input wire signed [7:0] real_in,
    input wire signed [7:0] imag_in,
    output reg signed [7:0] real_out,
    output reg signed [7:0] imag_out,
    output reg valid
);

    // =============================
    // Edge detector
    // =============================
    reg start_d;
    wire sqrt_start;

    always @(posedge clk) begin
        start_d <= start;
    end

    assign sqrt_start = start & ~start_d;

    // =============================
    // Pipeline depth (sqrt latency)
    // =============================
    localparam LATENCY = 8;

    // =============================
    // Pipeline de dados (real/imag)
    // =============================
    reg signed [7:0] real_pipe [0:LATENCY-1];
    reg signed [7:0] imag_pipe [0:LATENCY-1];

    integer k;

    always @(posedge clk) begin
        if (sqrt_start) begin
            real_pipe[0] <= real_in;
            imag_pipe[0] <= imag_in;
        end

        for (k = 1; k < LATENCY; k = k + 1) begin
            real_pipe[k] <= real_pipe[k-1];
            imag_pipe[k] <= imag_pipe[k-1];
        end
    end

    // =============================
    // Registro de norm_squared
    // =============================
    reg [15:0] norm_squared_reg;

    always @(posedge clk) begin
        if (sqrt_start) begin
            norm_squared_reg <= (real_in * real_in) + (imag_in * imag_in);
        end
    end

    // =============================
    // Instância do sqrt
    // =============================
    wire [15:0] norm;
    wire sqrt_busy;
    wire sqrt_valid;

    sqrt_int #(.WIDTH(16)) sqrt_inst (
        .clk(clk),
        .start(sqrt_start),
        .busy(sqrt_busy),
        .valid(sqrt_valid),
        .rad(norm_squared_reg),
        .root(norm),
        .rem()
    );

    // =============================
    // Escalonamento (usando pipeline alinhado)
    // =============================
    wire signed [15:0] real_scaled;
    wire signed [15:0] imag_scaled;

    assign real_scaled = (norm != 0) ? (real_pipe[LATENCY-1] <<< 8) / $signed(norm) : 16'sd0;
    assign imag_scaled = (norm != 0) ? (imag_pipe[LATENCY-1] <<< 8) / $signed(norm) : 16'sd0;

    // =============================
    // Saída
    // =============================
    always @(posedge clk) begin
        if (sqrt_valid) begin
            real_out <= real_scaled[15:8];
            imag_out <= imag_scaled[15:8];
            valid <= 1;
        end else begin
            valid <= 0;
        end
    end

endmodule

module sqrt_int #(parameter WIDTH = 16) (     // width of radicand
    input wire clk,
    input wire start,            // start signal
    output reg busy,             // calculation in progress
    output reg valid,            // root and rem are valid
    input wire [WIDTH-1:0] rad,  // radicand
    output reg [WIDTH-1:0] root, // root
    output reg [WIDTH-1:0] rem   // remainder
);

    reg [WIDTH-1:0] x, x_next;    
    reg [WIDTH-1:0] q, q_next;    
    reg [WIDTH+1:0] ac, ac_next;  
    reg [WIDTH+1:0] test_res;     

    localparam ITER = WIDTH >> 1;           
    reg [$clog2(ITER)-1:0] i;               

    always @(*) begin
        test_res = ac - {q, 2'b01};

        if (test_res[WIDTH+1] == 0) begin    
            {ac_next, x_next} = {test_res[WIDTH-1:0], x, 2'b0};
            q_next = {q[WIDTH-2:0], 1'b1};
        end else begin                      
            {ac_next, x_next} = {ac[WIDTH-1:0], x, 2'b0};
            q_next = q << 1;
        end
    end

    
    always @(posedge clk) begin
        if (start) begin
            busy <= 1'b1;
            valid <= 1'b0;
            i <= 0;
            q <= 0;
            {ac, x} <= {{WIDTH{1'b0}}, rad, 2'b0};
        end 
        else if (busy) begin
            if (i == ITER-1) begin
                busy <= 1'b0;
                valid <= 1'b1;
                root <= q_next;
                rem <= ac_next[WIDTH+1:2];
            end 
            else begin
                i <= i + 1;
                x <= x_next;
                ac <= ac_next;
                q <= q_next;
            end
        end
    end

endmodule
