`timescale 1ns / 1ps

module tb_ascon_mac_coverage();

    // --- 1. Khai báo tín hiệu ---
    reg clk, rst_n, start;
    reg [127:0] key;
    reg [63:0]  data_in_0, data_in_1, data_in_2, data_in_3;
    reg data_valid, last_block;
    
    wire [127:0] tag;
    wire         valid_out, ready;

    // Biến hỗ trợ đọc file
    integer file, r, i, num_chunks;
    reg [127:0] expected_tag;
    reg [255:0] temp_chunk_256; // Bộ nhớ đệm cho khối 256-bit

    // Thống kê
    integer total_tests = 0;
    integer pass_count  = 0;
    real    success_rate;

    // --- 2. Kết nối Module UUT ---
    ascon_all uut (
        .clk(clk), 
        .rst_n(rst_n), 
        .start(start),
        .mode_sel(2'b01),      // Chế độ MAC
        .key(key), 
        .nonce(128'b0), 
        .t_length(32'b0), 
        .data_in_0(data_in_0), 
        .data_in_1(data_in_1), 
        .data_in_2(data_in_2), 
        .data_in_3(data_in_3),
        .data_valid(data_valid), 
        .last_block(last_block), 
        .decrypt_mode(1'b0),
        .is_ad_phase(1'b0), 
        .tag(tag), 
        .valid_out(valid_out), 
        .ready(ready)
    );

    // Xung Clock 100MHz
    initial begin clk = 0; forever #5 clk = ~clk; end

    // --- 3. Task nạp dữ liệu cụm 256-bit ---
    task feed_chunk_256;
        input [255:0] chunk;
        input is_last;
    begin
        @(posedge clk);
        // Chia khối 256-bit thành 4 cổng 64-bit đầu vào
        data_in_0 = chunk[255:192]; 
        data_in_1 = chunk[191:128];
        data_in_2 = chunk[127:64];
        data_in_3 = chunk[63:0];
        
        data_valid = 1; 
        last_block = is_last;
        
        @(posedge clk);
        data_valid = 0;
        last_block = 0;
        
        // Đợi UUT xử lý xong hoán vị của khối 256-bit này
        wait(ready == 0); 
        wait(ready == 1);
    end
    endtask

    // --- 4. Logic kiểm thử chính ---
    initial begin
        rst_n = 0; start = 0;
        data_in_0 = 0; data_in_1 = 0; data_in_2 = 0; data_in_3 = 0;
        data_valid = 0; last_block = 0;
        
        file = $fopen("vectors_mac_256.txt", "r");
        if (file == 0) begin $display("FAILED TO OPEN FILE"); $finish; end

        #50 rst_n = 1; #20;

        while (!$feof(file)) begin
            // 1. Đọc Key
            r = $fscanf(file, "%h", key);
            
            if (r == 1) begin 
                total_tests = total_tests + 1;
                
                // --- Phase 1: Init ---
                @(posedge clk); start = 1; @(posedge clk); start = 0;
                wait(ready == 0); wait(ready == 1);

                // 2. Đọc số lượng cụm 256-bit (num_chunks)
                r = $fscanf(file, "%d", num_chunks);
                
                // --- Phase 2: Absorb Chunks ---
                for (i = 0; i < num_chunks; i = i + 1) begin
                    // Đọc chuỗi 64 ký tự hex tương ứng 256-bit
                    r = $fscanf(file, "%h", temp_chunk_256);
                    feed_chunk_256(temp_chunk_256, (i == num_chunks - 1));
                end

                // --- Phase 3: Finalization & Verify ---
                r = $fscanf(file, "%h", expected_tag);
                
                wait(valid_out == 1);
                #1; 
                
                if (tag === expected_tag) begin
                    pass_count = pass_count + 1;
                    $display("[TIME: %0t] MAC CASE %0d: PASSED", $time, total_tests);
                end else begin
                    $display("[TIME: %0t] MAC CASE %0d: FAILED | Expected: %h | Got: %h", 
                              $time, total_tests, expected_tag, tag);
                end
                #100;
            end
        end

        // --- 5. Báo cáo ---
        success_rate = (pass_count * 100.0) / total_tests;
        $display("\n==========================================");
        $display("   ASCON-MAC 256-BIT RATE TEST REPORT     ");
        $display("==========================================");
        $display(" Total Cases : %0d | Passed : %0d", total_tests, pass_count);
        $display(" SUCCESS RATE: %0.2f %%", success_rate);
        $display("==========================================\n");

        $fclose(file); $finish;
    end

endmodule