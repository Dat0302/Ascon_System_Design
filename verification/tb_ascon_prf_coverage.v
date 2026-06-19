`timescale 1ns / 1ps

module tb_ascon_prf_coverage();

    // --- 1. Khai báo tín hiệu ---
    reg clk, rst_n, start;
    reg [127:0] key;
    reg [63:0]  data_in_0, data_in_1, data_in_2, data_in_3;
    reg data_valid, last_block;
    reg [31:0]  t_length;
    wire [63:0] data_out_0, data_out_1;
    wire [127:0] tag; 
    wire         valid_out, ready;

    // Biến hỗ trợ đọc file
    integer file, r, i, num_chunks;
    reg [31:0]  temp_t_length;
    
    // MỞ RỘNG BỘ ĐỆM LÊN 512 BITS ĐỂ CHỨA VỪA T_LENGTH = 512
    reg [511:0] expected_prf_out;
    reg [255:0] temp_chunk_256;
    reg [511:0] captured_prf_out;
    integer squeezed_bits;

    // Thống kê bộ đếm Coverage
    integer total_tests = 0;
    integer pass_count  = 0;
    real    success_rate;

    // --- 2. Kết nối Module UUT ---
    ascon_all uut (
        .clk(clk), 
        .rst_n(rst_n), 
        .start(start),
        .mode_sel(2'b10),     
        .key(key), 
        .nonce(128'b0),        
        .t_length(t_length),  
        .data_in_0(data_in_0), 
        .data_in_1(data_in_1), 
        .data_in_2(data_in_2), 
        .data_in_3(data_in_3),
        .data_valid(data_valid), 
        .last_block(last_block), 
        .decrypt_mode(1'b0),   
        .is_ad_phase(1'b0),    
        .data_out_0(data_out_0), 
        .data_out_1(data_out_1), 
        .tag(tag),      
        .valid_out(valid_out), 
        .ready(ready)
    );

    // Xung Clock 100MHz
    initial begin clk = 0; forever #5 clk = ~clk; end

    // --- 3. Task nạp dữ liệu (Sửa lỗi Race Condition bằng negedge) ---
    task feed_chunk_256;
        input [255:0] chunk;
        input is_last;
    begin
        @(negedge clk); // ĐỔI SANG NEGEDGE CLK
        data_in_0 = chunk[255:192];
        data_in_1 = chunk[191:128];
        data_in_2 = chunk[127:64];
        data_in_3 = chunk[63:0];
        
        data_valid = 1; 
        last_block = is_last; 
        
        @(negedge clk);
        data_valid = 0;
        last_block = 0;
        
        // Đợi module phản hồi
        wait(ready == 0); 
        wait(ready == 1); 
    end
    endtask

    // --- 4. Logic kiểm thử chính ---
    initial begin
        rst_n = 0;
        start = 0; t_length = 32'b0; 
        data_in_0 = 0; data_in_1 = 0; data_in_2 = 0; data_in_3 = 0;
        data_valid = 0; last_block = 0; 
        expected_prf_out = 0;
        captured_prf_out = 512'b0;
        
        // Thay đổi đường dẫn đến file Test Vector của bạn nếu cần
        file = $fopen("vectors_prf_256_new.txt", "r");
        if (file == 0) begin 
            $display("FAILED TO OPEN VECTORS_PRF_256 FILE");
            $finish; 
        end

        #50 rst_n = 1; #20;

        while (!$feof(file)) begin
            r = $fscanf(file, "%h %d", key, temp_t_length);
            if (r == 2) begin 
                total_tests = total_tests + 1;
                t_length = temp_t_length; 
                captured_prf_out = 512'b0; 
                expected_prf_out = 512'b0;
                
                // --- Phase 1: Initialization ---
                @(posedge clk); start = 1;  
                @(posedge clk); start = 0; 
                wait(ready == 0); 
                wait(ready == 1);

                // --- Phase 2: Absorb Message Chunks ---
                r = $fscanf(file, "%d", num_chunks);
                for (i = 0; i < num_chunks; i = i + 1) begin
                    r = $fscanf(file, "%h", temp_chunk_256);
                    feed_chunk_256(temp_chunk_256, (i == num_chunks - 1));
                end

                // --- Phase 3: Squeeze ---
                // CHỐNG TRƯỢT FILE: Chỉ đọc Expected Hex nếu t_length > 0
                if (t_length > 0) begin
                    r = $fscanf(file, "%h", expected_prf_out);
                end

                squeezed_bits = 0;
                if (t_length == 0) begin
                    // Dù độ dài = 0, phần cứng vẫn xuất 1 block rỗng theo chuẩn ASCON và chờ xác nhận
                    wait(valid_out == 1);
                    @(negedge clk); data_valid = 1;
                    @(negedge clk); data_valid = 0;
                end else begin
                    // VÒNG LẶP ĐỘNG: Tự động vắt cho đến khi đủ t_length
                    while (squeezed_bits < t_length) begin
                        wait(valid_out == 1);
                        @(negedge clk); 
                        
                        // Chép Data vào vị trí tương ứng trên thanh ghi 512-bit
                        if (squeezed_bits == 0) begin
                            captured_prf_out[511:448] = data_out_0;
                            captured_prf_out[447:384] = data_out_1;
                        end else if (squeezed_bits == 128) begin
                            captured_prf_out[383:320] = data_out_0;
                            captured_prf_out[319:256] = data_out_1;
                        end else if (squeezed_bits == 256) begin
                            captured_prf_out[255:192] = data_out_0;
                            captured_prf_out[191:128] = data_out_1;
                        end else if (squeezed_bits == 384) begin
                            captured_prf_out[127:64]  = data_out_0;
                            captured_prf_out[63:0]    = data_out_1;
                        end
                        
                        data_valid = 1;
                        @(negedge clk);
                        data_valid = 0;
                        
                        squeezed_bits = squeezed_bits + 128;
                        
                        // Đợi phần cứng hạ cờ valid trước khi xin block kế
                        if (squeezed_bits < t_length) begin
                            wait(valid_out == 0); 
                        end
                    end
                end
                
                wait(ready == 1 && valid_out == 0);

                // --- Phase 4: So sánh kết quả ---
                if (t_length == 0) begin
                    pass_count = pass_count + 1;
                    // $display("[TIME: %0t] PRF CASE %0d (len=0): PASSED", $time, total_tests);
                end 
                else if (t_length == 64) begin
                    if (captured_prf_out[511:448] === expected_prf_out[63:0]) pass_count = pass_count + 1;
                    else $display("FAILED CASE %0d (len=64) | Exp: %h | Got: %h", total_tests, expected_prf_out[63:0], captured_prf_out[511:448]);
                end 
                else if (t_length == 128) begin
                    if (captured_prf_out[511:384] === expected_prf_out[127:0]) pass_count = pass_count + 1;
                    else $display("FAILED CASE %0d (len=128)", total_tests);
                end 
                else if (t_length == 256) begin
                    if (captured_prf_out[511:256] === expected_prf_out[255:0]) pass_count = pass_count + 1;
                    else $display("FAILED CASE %0d (len=256)", total_tests);
                end
                else if (t_length == 384) begin
                    if (captured_prf_out[511:128] === expected_prf_out[383:0]) pass_count = pass_count + 1;
                    else $display("FAILED CASE %0d (len=384)", total_tests);
                end
                else if (t_length == 512) begin
                    if (captured_prf_out[511:0] === expected_prf_out[511:0]) pass_count = pass_count + 1;
                    else $display("FAILED CASE %0d (len=512)", total_tests);
                end

                #100;
            end
        end

        // --- 5. Báo cáo tổng kết ---
        if (total_tests > 0) begin
            success_rate = (pass_count * 100.0) / total_tests;
            $display("\n==========================================");
            $display("      ASCON-PRF HARDWARE TEST REPORT      ");
            $display("==========================================");
            $display(" Total Testcases Run : %0d", total_tests);
            $display(" Total Passed        : %0d", pass_count);
            $display(" Total Failed        : %0d", total_tests - pass_count);
            $display(" SUCCESS RATE        : %0.2f %%", success_rate);
            $display("==========================================\n");
        end

        $fclose(file);
        $finish; 
    end

endmodule