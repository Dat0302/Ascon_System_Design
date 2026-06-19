`timescale 1ns / 1ps

module tb_ascon_hash_coverage();

    // --- 1. Khai báo tín hiệu ---
    reg clk, rst_n, start;
    reg [1:0]  mode_sel;
    reg [127:0] key, nonce;
    reg [31:0]  t_length;
    reg [63:0]  data_in_0, data_in_1, data_in_2, data_in_3;
    reg data_valid, last_block, decrypt_mode, is_ad_phase;
    
    wire [63:0]  data_out_0, data_out_1;
    wire [127:0] tag;
    wire         valid_out, ready;

    // Biến hỗ trợ đọc file
    integer file, r, i, num_blocks, block_count;
    reg [255:0] expected_hash;
    reg [63:0]  temp_block_64;
    
    // Bộ đệm lưu kết quả Hash cuối cùng
    reg [255:0] hash_result;

    // Thống kê bộ đếm Coverage
    integer total_tests = 0;
    integer pass_count  = 0;
    real    success_rate;

    // --- 2. Kết nối Module UUT (Ascon ALL) ---
    ascon_all uut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .mode_sel(mode_sel), .key(key), .nonce(nonce), .t_length(t_length),
        .data_in_0(data_in_0), .data_in_1(data_in_1), .data_in_2(data_in_2), .data_in_3(data_in_3),
        .data_valid(data_valid), .last_block(last_block),
        .decrypt_mode(decrypt_mode), .is_ad_phase(is_ad_phase),
        .data_out_0(data_out_0), .data_out_1(data_out_1),
        .tag(tag), .valid_out(valid_out), .ready(ready)
    );

    // Xung Clock 100MHz (Chu kỳ 10ns)
    initial begin clk = 0; forever #5 clk = ~clk; end

    // --- 3. Task nạp dữ liệu khối 64-bit (Dựa theo luồng hoạt động chuẩn) ---
    task feed_msg_block;
        input [63:0] din;
        input is_last;
    begin
        // Đợi đồng bộ cạnh lên clock
        @(posedge clk);
        data_in_0  = din; 
        data_valid = 1; 
        last_block = is_last;
        
        @(posedge clk);
        data_valid = 0;
        last_block = 0;
        data_in_0  = 64'b0; // Clear đường truyền dữ liệu
        
        // Chờ module xử lý xong khối hiện tại (ready hạ xuống rồi kéo lên lại)
        wait(ready == 0); 
        wait(ready == 1);
    end
    endtask

    // --- 4. Logic kiểm thử chính ---
    initial begin
        // Thiết lập cấu hình mặc định ban đầu cho chế độ HASH
        rst_n = 0; start = 0; 
        mode_sel = 2'b11;    
        key = 0; nonce = 0; t_length = 0;
        data_in_0 = 0; data_in_1 = 0; data_in_2 = 0; data_in_3 = 0;
        data_valid = 0; last_block = 0; decrypt_mode = 0; is_ad_phase = 0;
        hash_result = 0; block_count = 0;
        
        // Mở file vector Hash đã phân nhóm theo khối tăng dần
        file = $fopen("D:/altera/ASCON_TEST/vectors_hash.txt", "r");
        if (file == 0) begin 
            $display("FAILED TO OPEN VECTORS_HASH FILE"); 
            $finish; 
        end

        #50 rst_n = 1; #20;

        while (!$feof(file)) begin
            // Đọc số lượng khối dữ liệu 64-bit ở đầu mỗi dòng
            r = $fscanf(file, "%d", num_blocks);
            
            if (r == 1) begin 
                total_tests = total_tests + 1;
                hash_result = 256'b0; 
                block_count = 0;

                // Đồng bộ hóa chu trình: Chờ phần cứng rảnh rỗi (ready == 1)
                if (ready == 0) wait(ready == 1);
                
                // --- PHASE 1: INITIALIZATION (BƯỚC 1) ---
                @(posedge clk); 
                start = 1; 
                @(posedge clk); 
                start = 0;
                wait(ready == 1); // Đợi module nạp IV xong và sẵn sàng

                // --- PHASE 2: ABSORB MESSAGE BLOCKS (BƯỚC 2) ---
                for (i = 0; i < num_blocks; i = i + 1) begin
                    r = $fscanf(file, "%h", temp_block_64);
                    // Đẩy từng khối vào, bật last_block ở khối cuối cùng
                    feed_msg_block(temp_block_64, (i == num_blocks - 1));
                end

					// --- PHASE 3: SQUEEZING HASH VALUE (BƯỚC 3 ĐÃ SỬA CHUẨN SIMULATION) ---
                r = $fscanf(file, "%h", expected_hash);
                
                // Thu thập đúng 4 khối bằng cơ chế bắt tay (Handshake)
                while (block_count < 4) begin
                    wait(valid_out == 1);
                    @(posedge clk); // Đợi ổn định tại sườn lên của clock
                    
                    hash_result = {hash_result[191:0], data_out_0};
                    block_count = block_count + 1;
                    
                    // Phát xung báo phần cứng chạy tiếp
                    data_valid = 1;
                    @(posedge clk);
                    data_valid = 0;
                    
                    // CHỐT CHẶN QUAN TRỌNG NHẤT (FIX DEADLOCK):
                    // Bắt buộc Testbench phải đợi Core xác nhận hạ cờ xuống 0
                    // Nếu không có dòng này, Testbench sẽ đọc đúp dữ liệu cũ!
                    wait(valid_out == 0); 
                end
                
                // Đợi FSM hoàn tất dọn dẹp về trạng thái DONE
                wait(ready == 1 && valid_out == 0);

                // --- PHASE 4: VERIFY AND DISPLAY (BƯỚC 4) ---
                if (hash_result === expected_hash) begin
                    pass_count = pass_count + 1;
                    $display("[TIME: %0t] HASH CASE %0d (blocks=%0d): PASSED", $time, total_tests, num_blocks);
                end else begin
                    $display("[TIME: %0t] HASH CASE %0d FAILED!", $time, total_tests);
                    $display("  Expected Hash: %h", expected_hash);
                    $display("  Received Hash: %h", hash_result);
                end

                // Khoảng nghỉ ngắn ổn định hệ thống trước khi bắt đầu case tiếp theo
                #100; 
            end
        end

        // --- 5. Báo cáo tổng kết hệ thống ---
        if (total_tests > 0) begin
            success_rate = (pass_count * 100.0) / total_tests;
            $display("\n==========================================");
            $display("     ASCON-HASH256 HARDWARE TEST REPORT   ");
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