`timescale 1ns / 1ps

module tb_ascon_coverage();
    reg clk, rst_n, start;
    reg [127:0] key, nonce;
    reg [31:0]  t_length;
    reg [63:0]  data_in_0;
    reg         data_valid, last_block, is_ad_phase, ad_empty, decrypt_mode;
    
    wire [63:0]  data_out_0;
    wire [127:0] tag;
    wire         valid_out, ready;

    integer file, r, i, num_ad, num_pt;
    reg [127:0] expected_tag;
    reg [63:0]  temp_data;
    integer total_tests = 0, pass_count = 0;

    // Khởi tạo HW
    ascon_all uut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .mode_sel(2'b00), .key(key), .nonce(nonce), .t_length(t_length),
        .data_in_0(data_in_0), .data_in_1(64'b0), .data_in_2(64'b0), .data_in_3(64'b0),
        .data_valid(data_valid), .last_block(last_block), .decrypt_mode(decrypt_mode), 
        .is_ad_phase(is_ad_phase), .ad_empty(ad_empty),
        .data_out_0(data_out_0), .tag(tag), .valid_out(valid_out), .ready(ready)
    );

    initial begin clk = 0; forever #5 clk = ~clk; end

    // =========================================================================
    // HÀM TỰ ĐỘNG DÒ TÌM T_LENGTH TỪ BLOCK ĐÃ ĐƯỢC PADDING CỦA FILE VECTOR
    // =========================================================================
    function [31:0] detect_t_length;
        input [63:0] block;
        begin
            if      ((block & 64'h00000000000000FF) == 64'h0000000000000080) detect_t_length = 7;
            else if ((block & 64'h000000000000FFFF) == 64'h0000000000008000) detect_t_length = 6;
            else if ((block & 64'h0000000000FFFFFF) == 64'h0000000000800000) detect_t_length = 5;
            else if ((block & 64'h00000000FFFFFFFF) == 64'h0000000080000000) detect_t_length = 4;
            else if ((block & 64'h000000FFFFFFFFFF) == 64'h0000008000000000) detect_t_length = 3;
            else if ((block & 64'h0000FFFFFFFFFFFF) == 64'h0000800000000000) detect_t_length = 2;
            else if ((block & 64'h00FFFFFFFFFFFFFF) == 64'h0080000000000000) detect_t_length = 1;
            else if ((block & 64'hFFFFFFFFFFFFFFFF) == 64'h8000000000000000) detect_t_length = 0;
            else detect_t_length = 8;
        end
    endfunction
    // =========================================================================

    initial begin
        rst_n = 0; start = 0;
        data_valid = 0; last_block = 0; 
        is_ad_phase = 0; ad_empty = 0; data_in_0 = 0; decrypt_mode = 0;
        t_length = 8;
        
        file = $fopen("D:/altera/ASCON_TEST/vectors.txt", "r");
        if (file == 0) begin $display("File error"); $finish; end

        #50 rst_n = 1; #20;

        while ($fscanf(file, "%h %h %d", key, nonce, num_ad) == 3) begin
            total_tests = total_tests + 1;
            ad_empty = (num_ad == 0);
            
            // --- ĐỒNG BỘ: Kích hoạt Start ---
            @(posedge clk);
            start = 1; 
            @(posedge clk); 
            start = 0;
            
            wait(ready == 0);
            wait(ready == 1); 

            // --- Phase 2: AD ---
            for (i = 0; i < num_ad; i = i + 1) begin
                r = $fscanf(file, "%h", temp_data);
                @(posedge clk);
                is_ad_phase = 1; data_in_0 = temp_data; data_valid = 1;
                
                if (i == num_ad - 1) begin
                    last_block = 1;
                    t_length = detect_t_length(temp_data);
                end else begin
                    last_block = 0;
                    t_length = 8;
                end
                
                @(posedge clk);
                data_valid = 0; last_block = 0;
                
                // Đảm bảo module đã nhận và xử lý xong
                wait(ready == 0);
                wait(ready == 1);
                
                // Chỉ delay nếu CHƯA PHẢI là block cuối
                if (i < num_ad - 1) #10;
            end

            // --- Phase 3: PT ---
            r = $fscanf(file, "%d", num_pt);
            for (i = 0; i < num_pt; i = i + 1) begin
                r = $fscanf(file, "%h", temp_data);
                @(posedge clk);
                is_ad_phase = 0; data_in_0 = temp_data; data_valid = 1;
                
                if (i == num_pt - 1) begin
                    last_block = 1;
                    t_length = detect_t_length(temp_data);
                end else begin
                    last_block = 0;
                    t_length = 8;
                end
                
                @(posedge clk);
                data_valid = 0; last_block = 0;
                
                // Đảm bảo module đã nhận và xử lý xong
                wait(ready == 0);
                wait(ready == 1);
                
                // Chỉ delay nếu CHƯA PHẢI là block cuối
                if (i < num_pt - 1) #10;
            end

            // --- Phase 4: Verify Tag ---
            r = $fscanf(file, "%h", expected_tag);
            
            // Tại điểm này, HW đang đứng ở trạng thái DONE. Tag ĐÃ SẴN SÀNG.
            // Ta không cần wait(valid_out == 1) nữa vì nó có thể đã trôi qua.
            // Chỉ cần delay 1ns để đảm bảo Waveform cập nhật ổn định trước khi so sánh.
            #1; 
            
            if (tag === expected_tag) begin
                pass_count = pass_count + 1;
                $display("CASE %0d PASSED", total_tests);
            end else begin
                $display("CASE %0d FAILED! Exp: %h, Got: %h", total_tests, expected_tag, tag);
            end
            
            // Nghỉ 200ns để module an toàn chuyển từ DONE về IDLE
            #200;
        end
        
        $fclose(file); 
        $display("========================================");
        $display("Total: %0d | Passed: %0d | Failed: %0d", total_tests, pass_count, total_tests - pass_count);
        $display("========================================");
        $finish;
    end
endmodule