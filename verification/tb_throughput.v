`timescale 1ns / 1ps

module tb_throughput;

    // Khai báo các tín hiệu
    reg clk;
    reg rst_n;
    reg start;
    reg [1:0] mode_sel;
    reg [127:0] key;
    reg [127:0] nonce;
    reg [31:0] t_length;
    reg [63:0] data_in_0, data_in_1, data_in_2, data_in_3;
    reg data_valid;
    reg last_block;
    reg decrypt_mode;
    reg is_ad_phase;
    reg ad_empty;

    wire [63:0] data_out_0;
    wire [63:0] data_out_1;
    wire [127:0] tag;
    wire valid_out;
    wire ready;

    // Chu kỳ Clock = 10ns (Tương đương 100MHz)
    localparam CLK_PERIOD = 10;
    
    // Biến dùng để đếm chu kỳ
    integer start_time, end_time, total_cycles;
    real cpb; // Cycles per Byte
    reg squeeze_done; // Cờ an toàn dùng để thoát vòng lặp

    // Khởi tạo Module ASCON
    ascon_all uut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .mode_sel(mode_sel), .key(key), .nonce(nonce), .t_length(t_length),
        .data_in_0(data_in_0), .data_in_1(data_in_1), .data_in_2(data_in_2), .data_in_3(data_in_3),
        .data_valid(data_valid), .last_block(last_block), .decrypt_mode(decrypt_mode), 
        .is_ad_phase(is_ad_phase), .ad_empty(ad_empty),
        .data_out_0(data_out_0), .data_out_1(data_out_1), .tag(tag),
        .valid_out(valid_out), .ready(ready)
    );

    // Tạo xung nhịp Clock
    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // ====================================================================
    // TASK CHUNG ĐỂ BƠM DỮ LIỆU VÀ ĐẾM CHU KỲ
    // ====================================================================
    task run_throughput_test;
        input [1:0]  test_mode;
        input [31:0] payload_bytes;
        input [8*20:1] mode_name; 
        
        integer bytes_remaining;
        integer block_size_bytes;
        
        begin
            mode_sel = test_mode;
            key = 128'h0123456789ABCDEF0123456789ABCDEF;
            nonce = 128'h00000000000000000000000000000001;
            t_length = payload_bytes;
            decrypt_mode = 0;
            is_ad_phase = 0;
            ad_empty = 1; 
            
            if (test_mode == 2'b00 || test_mode == 2'b11) begin
                block_size_bytes = 8;
            end else begin
                block_size_bytes = 32;
            end

            bytes_remaining = payload_bytes;
            if (bytes_remaining == 0) begin
                bytes_remaining = 1; 
            end

            // Ép cờ start = 0 và đợi 5 nhịp clock để FSM xả trạng thái
            start = 0;
            data_valid = 0;
            repeat(5) @(negedge clk); 
            
            // PHÁT LỆNH START VÀ BẮT ĐẦU BẤM GIỜ
            start = 1;
            start_time = $time;
            @(negedge clk);
            start = 0;

            // VÒNG LẶP BƠM DỮ LIỆU
            while (bytes_remaining > 0) begin
                wait(ready == 1); 
                @(negedge clk);
                
                data_valid = 1;
                data_in_0 = 64'hAABBCCDDEEFF0011; 
                data_in_1 = 64'h2233445566778899;
                data_in_2 = 64'h1111111111111111;
                data_in_3 = 64'h2222222222222222;
                
                if (bytes_remaining <= block_size_bytes) begin
                    last_block = 1;
                    bytes_remaining = 0;
                end else begin
                    last_block = 0;
                    bytes_remaining = bytes_remaining - block_size_bytes;
                end
                
                @(negedge clk);
                data_valid = 0; 
                
                wait(ready == 0); 
            end

            // CHỜ KẾT THÚC 
            if (test_mode == 2'b11 || test_mode == 2'b10) begin
                squeeze_done = 0;
                while (squeeze_done == 0) begin
                    wait(ready == 1); 
                    @(negedge clk);
                    
                    if (valid_out == 1) begin
                        data_valid = 1;
                        @(negedge clk);
                        data_valid = 0;
                    end else begin
                        squeeze_done = 1; 
                    end
                end
            end else begin
                wait(valid_out == 1 && ready == 1); 
            end
            
            // CHỐT THỜI GIAN VÀ TÍNH TOÁN
            end_time = $time;
            total_cycles = (end_time - start_time) / CLK_PERIOD;
            cpb = total_cycles * 1.0 / payload_bytes;

            $display("| %-10s | %-12d | %-12d | %-10.2f cpb |", mode_name, payload_bytes, total_cycles, cpb);
        end
    endtask

    // ====================================================================
    // KỊCH BẢN CHẠY TEST ĐỒNG LOẠT (Đã thêm 2048 và 4096)
    // ====================================================================
    initial begin
        rst_n = 0; start = 0; data_valid = 0; last_block = 0;
        #25; rst_n = 1;
        #10;
        
        $display("\n=================================================================");
        $display("          ASCON PRACTICAL THROUGHPUT REPORT (CYCLE/BYTE)         ");
        $display("=================================================================");
        $display("| Mode       | Payload (Bytes)| Total Cycles | Cycles Per Byte |");
        $display("|------------|----------------|--------------|-----------------|");

        // TEST CHẾ ĐỘ AEAD 
        run_throughput_test(2'b00, 1,    "AEAD");
        run_throughput_test(2'b00, 1024, "AEAD");
        run_throughput_test(2'b00, 2048, "AEAD");
        run_throughput_test(2'b00, 4096, "AEAD");
        $display("|------------|----------------|--------------|-----------------|");

        // TEST CHẾ ĐỘ HASH 
        run_throughput_test(2'b11, 1,    "HASH");
        run_throughput_test(2'b11, 1024, "HASH");
        run_throughput_test(2'b11, 2048, "HASH");
        run_throughput_test(2'b11, 4096, "HASH");
        $display("|------------|----------------|--------------|-----------------|");

        // TEST CHẾ ĐỘ MAC
        run_throughput_test(2'b01, 1,    "MAC");
        run_throughput_test(2'b01, 1024, "MAC");
        run_throughput_test(2'b01, 2048, "MAC");
        run_throughput_test(2'b01, 4096, "MAC");
        $display("|------------|----------------|--------------|-----------------|");

        // TEST CHẾ ĐỘ PRF
        run_throughput_test(2'b10, 1,    "PRF");
        run_throughput_test(2'b10, 1024, "PRF");
        run_throughput_test(2'b10, 2048, "PRF");
        run_throughput_test(2'b10, 4096, "PRF");
        
        $display("=================================================================\n");
        $stop;
    end

endmodule