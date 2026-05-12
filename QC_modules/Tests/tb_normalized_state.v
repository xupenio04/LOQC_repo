`timescale 1ns / 1ps

module tb_normalized_state;

    localparam NUM_QUBITS = 1;
    localparam N_STATES = 2**NUM_QUBITS;      // 2 states
    localparam WIDTH = 16;

    reg clk;
    reg start;
    reg [WIDTH-1:0] state_in [0:N_STATES-1];
    wire [WIDTH-1:0] state_out [0:N_STATES-1];
    wire [WIDTH-1:0] norm_out;

    // DUT instantiation
    normalized_state #(.NUM_QUBITS(NUM_QUBITS)) dut (
        .state_in(state_in),
        .clk(clk),
        .start(start),
        .state_out(state_out),
        .norm_out(norm_out)
    );

    // Clock generation: 10 ns period
    always #5 clk = ~clk;

    // ------------------------------------------------------------------------
    // Task to apply a test vector and check results
    task automatic apply_test;
        input [WIDTH-1:0] in0, in1;
        input [WIDTH-1:0] expected_norm;
        begin
            state_in[0] = in0;
            state_in[1] = in1;
            @(posedge clk);          // allow state_in to settle
            // Pulse start
            start = 1'b1;
            @(posedge clk);
            start = 1'b0;

            // Wait for sqrt_int to assert valid
            wait(dut.sqrt_inst.valid == 1'b1);
            // Wait ONE full cycle for norm_out to be updated inside normalized_state
            @(posedge clk);
            // Now wait one more cycle so that the nonblocking assignment actually takes effect
            @(posedge clk);

            // Check state_out (should equal state_in, registered)
            if (state_out[0] !== in0)
                $error("state_out[0] mismatch: got %h, expected %h", state_out[0], in0);
            if (state_out[1] !== in1)
                $error("state_out[1] mismatch: got %h, expected %h", state_out[1], in1);

            // Check norm_out
            if (norm_out !== expected_norm)
                $error("norm_out mismatch: got %d, expected %d", norm_out, expected_norm);
            else
                $display("Test passed: in0=%h, in1=%h -> norm=%d", in0, in1, norm_out);

            // Advance one more cycle to cleanly separate tests
            @(posedge clk);
        end
    endtask

    // ------------------------------------------------------------------------
    initial begin
        clk = 0;
        start = 0;
        state_in[0] = 0;
        state_in[1] = 0;

        // Wait a few cycles for power-up, then force initialisation
        repeat(5) @(posedge clk);

        // Dummy test with (0,0) to clear all internal uninitialised registers
        // Ignore its result – it just brings the pipeline to a known state
        apply_test(16'h0000, 16'h0000, 0);

        // ---------- Real tests ----------
        // Test 1: positive values
        // in0 = 1 + 3j -> norm_sq = 10; in1 = 2 + 4j -> norm_sq = 20; sum=30, sqrt=5
        apply_test(16'h0103, 16'h0204, 5);

        // Test 2: negative real/imag
        // in0 = -2 + 2j -> 4+4=8; in1 = 0+0j -> sum=8, sqrt=2
        // -2 = 0xFE, +2 = 0x02  => 16'hFE02
        apply_test(16'hFE02, 16'h0000, 2);

        // Test 3: mixed signs
        // in0 = -3 + 4j -> 9+16=25; in1 = 5 - 12j -> 25+144=169; sum=194, sqrt=13
        // -3=0xFD, 4=0x04 => 16'hFD04; 5=0x05, -12=0xF4 => 16'h05F4
        apply_test(16'hFD04, 16'h05F4, 13);

        // Test 4: all zeros
        apply_test(16'h0000, 16'h0000, 0);

        // Test 5: larger numbers
        // in0 = 50+0j = 0x3200 -> 2500; in1 = 60+0j = 0x3C00 -> 3600; sum=6100, sqrt=78
        apply_test(16'h3200, 16'h3C00, 78);

        $display("All tests finished.");
        $stop;
    end

    // Optional waveform dump
    initial begin
        $dumpfile("tb_normalized_state.vcd");
        $dumpvars(0, tb_normalized_state);
    end

endmodule