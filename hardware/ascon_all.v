module ascon_all (
    input  wire clk, rst_n, start,
    input  wire [1:0] mode_sel,      // 00: AEAD, 01: MAC, 10: PRF, 11: HASH
    input  wire [127:0] key, nonce, 
    input  wire [31:0] t_length,
    input  wire [63:0] data_in_0, data_in_1, data_in_2, data_in_3, 
    input  wire data_valid, last_block, decrypt_mode, is_ad_phase, ad_empty,
    
    output reg  [63:0]  data_out_0, 
    output reg  [63:0]  data_out_1, 
    output reg  [127:0] tag,
    output reg          valid_out, ready
);
    wire [63:0] iv_prf = {16'h8080, 8'h8C, 8'h00, t_length};
    localparam IDLE=0, INIT_PERM=1, WAIT_DATA=2, RUN_PERM=3, FINALIZE=4, SQUEEZE=5, FINAL_PERM=6, DONE=7;
    
    reg [3:0]  state;
    reg [3:0]  round_cnt;
    reg [63:0] x0, x1, x2, x3, x4; 
    reg [127:0] key_reg;
    reg [31:0] bit_count; // Dùng để đếm số bit đã vắt cho PRF và HASH
    reg        last_block_reg, ad_phase_reg;
    
    wire [63:0] x0_n, x1_n, x2_n, x3_n, x4_n;
    wire is_aead = (mode_sel == 2'b00);
    wire is_hash = (mode_sel == 2'b11);
    
    // =========================================================================
    // BỘ TẠO MASK ĐỘNG CHO PARTIAL BLOCK AEAD
    // =========================================================================
    wire [2:0] valid_bytes = t_length[2:0];
    wire [63:0] keep_mask  = 64'hFFFFFFFF_FFFFFFFF >> (valid_bytes * 8);
    wire [63:0] data_mask  = ~keep_mask;
    wire [63:0] pad_bit    = 64'h80000000_00000000 >> (valid_bytes * 8);
    // =========================================================================

    // Logic chọn vòng hoán vị: Hash luôn dùng 12 vòng
    wire [3:0] perm_idx = (is_hash) ? round_cnt : 
                          (!is_aead) ? round_cnt : 
                          ((state == RUN_PERM) ? (round_cnt + 4'd6) : round_cnt);
                          
    ascon_permutation u_perm (
        .x0_in(x0), .x1_in(x1), .x2_in(x2), .x3_in(x3), .x4_in(x4), .round_idx(perm_idx),
        .x0_out(x0_n), .x1_out(x1_n), .x2_out(x2_n), .x3_out(x3_n), .x4_out(x4_n)
    );
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            ready <= 1; valid_out <= 0;
            x0<=0; x1<=0; x2<=0; x3<=0; x4<=0;
            tag<=0; data_out_0<=0; data_out_1 <= 0; bit_count <= 0;
        end else begin
            case (state)
                IDLE: begin
                    ready <= 1;
                    valid_out <= 0; bit_count <= 0; 
                    if (start) begin
                        ready <= 0;
                        key_reg <= key; round_cnt <= 0; state <= INIT_PERM;
                        if (mode_sel == 2'b01) begin      // MAC
                            x0 <= 64'h80808c0000000080;
                            x1 <= key[127:64]; x2 <= key[63:0];
                            x3 <= 64'b0; x4 <= 64'b0;
                        end else if (mode_sel == 2'b10) begin // PRF
                            x0 <= iv_prf;
                            x1 <= key[127:64]; x2 <= key[63:0];
                            x3 <= 64'b0; x4 <= 64'b0;
                        end else if (mode_sel == 2'b00) begin // AEAD
                            x0 <= 64'h80400c0600000000;
                            x1 <= key[127:64]; x2 <= key[63:0];
                            x3 <= nonce[127:64]; x4 <= nonce[63:0];
                        end else if (mode_sel == 2'b11) begin // HASHING
                            x0 <= 64'hee9398aadb67f03d;
                            x1 <= 64'h8bb21831c60f1002;
                            x2 <= 64'hb48a92db98d5da62; x3 <= 64'h43189921b8f8e3e8;
                            x4 <= 64'h348fa5c9d525e140;
                        end
                    end
                end

                INIT_PERM: begin
                    if (is_hash) begin
                        state <= WAIT_DATA;
                        ready <= 1;
                    end else if (round_cnt == 11) begin
                        x0 <= x0_n;
                        x1 <= x1_n; x2 <= x2_n;
                        
                        if (is_aead) begin 
                            x3 <= x3_n ^ key_reg[127:64];
                            if (ad_empty) begin
                                x4 <= x4_n ^ key_reg[63:0] ^ 64'h1;
                            end else begin
                                x4 <= x4_n ^ key_reg[63:0];
                            end
                        end else begin
                            x3 <= x3_n;
                            x4 <= x4_n;
                        end
                        
                        state <= WAIT_DATA;
                        ready <= 1; 
                        round_cnt <= 0;
                    end else begin
                        x0 <= x0_n;
                        x1 <= x1_n; x2 <= x2_n; x3 <= x3_n; x4 <= x4_n;
                        round_cnt <= round_cnt + 1;
                    end
                end

                WAIT_DATA: begin
                    valid_out <= 0;
                    if (data_valid) begin
                        ready <= 0;
                        round_cnt <= 0;
                        last_block_reg <= last_block; ad_phase_reg <= is_ad_phase;
                        
                        if (is_hash) begin
                            x0 <= x0 ^ data_in_0;
                            state <= RUN_PERM;
                        end else if (is_aead) begin
                            if (is_ad_phase) begin
                                // ĐÃ CẬP NHẬT: Thêm logic Mask và Padding cho block AD cuối cùng
                                if (last_block) begin
                                    x0 <= (x0 ^ (data_in_0 & data_mask)) ^ pad_bit;
                                end else begin
                                    x0 <= x0 ^ data_in_0;
                                end
                                state <= RUN_PERM;
                            end else begin
                                // Xử lý Đệm và Giữ trạng thái (AEAD Data Phase)
                                data_out_0 <= x0 ^ data_in_0;
                                if (last_block) begin
                                    if (decrypt_mode) begin
                                        x0 <= ((x0 & keep_mask) | (data_in_0 & data_mask)) ^ pad_bit;
                                    end else begin
                                        x0 <= (x0 ^ (data_in_0 & data_mask)) ^ pad_bit;
                                    end
                                    state <= FINALIZE;
                                end else begin
                                    x0 <= decrypt_mode ? data_in_0 : (x0 ^ data_in_0);
                                    state <= RUN_PERM;
                                end
                                valid_out <= 1;
                            end
                        end else begin // MAC/PRF (Không ảnh hưởng)
                            x0 <= x0 ^ data_in_0;
                            x1 <= x1 ^ data_in_1;
                            x2 <= x2 ^ data_in_2; x3 <= x3 ^ data_in_3;
                            if (last_block) x4 <= x4 ^ 64'h1;
                            state <= RUN_PERM;
                        end
                    end
                end

                RUN_PERM: begin
                    valid_out <= 0;
                    
                    if ((!is_aead && round_cnt == 11) || (is_aead && round_cnt == 5)) begin
                        x0 <= x0_n;
                        x1 <= x1_n; x2 <= x2_n; x3 <= x3_n;
                        if (is_aead && ad_phase_reg && last_block_reg) x4 <= x4_n ^ 64'h1;
                        else x4 <= x4_n;

                        if (last_block_reg) begin
                            if (is_hash || mode_sel == 2'b10) begin 
                                state <= SQUEEZE;
                                valid_out <= 1; 
                                data_out_0 <= x0_n;
                                if (mode_sel == 2'b11) data_out_1 <= 64'b0;
                                else                   data_out_1 <= x1_n;
                            end
                            else if (mode_sel == 2'b01) begin 
                                tag <= {x0_n, x1_n};
                                state <= DONE; 
                            end 
                            else if (is_aead && !ad_phase_reg) state <= FINALIZE;
                            else state <= WAIT_DATA;
                        end else state <= WAIT_DATA;
                        
                        ready <= 1; round_cnt <= 0;
                    end else begin
                        x0<=x0_n;
                        x1<=x1_n; x2<=x2_n; x3<=x3_n; x4<=x4_n;
                        round_cnt <= round_cnt + 1;
                    end
                end
                
                SQUEEZE: begin
                    data_out_0 <= x0;
                    if (mode_sel == 2'b11) data_out_1 <= 64'b0;
                    else                   data_out_1 <= x1;
                    
                    valid_out  <= 1;
                    ready      <= 1; 
                    
                    if (data_valid) begin 
                        valid_out <= 0;
                        ready     <= 0;
                        
                        if (mode_sel == 2'b11) begin
                            if (bit_count + 64 >= 256) state <= DONE;
                            else begin
                                state <= FINAL_PERM;
                                bit_count <= bit_count + 64;
                                round_cnt <= 0;
                            end
                        end else begin
                            if (bit_count + 128 >= t_length) state <= DONE;
                            else begin
                                state <= FINAL_PERM;
                                bit_count <= bit_count + 128;
                                round_cnt <= 0;
                            end
                        end
                    end
                end 

                FINALIZE: begin
                    valid_out <= 0;
                    x1 <= x1 ^ key_reg[127:64];
                    x2 <= x2 ^ key_reg[63:0];
                    state <= FINAL_PERM;
                    round_cnt <= 0;
                end

                FINAL_PERM: begin
                    valid_out <= 0;
                    if (round_cnt == 11) begin
                        x0<=x0_n;
                        x1<=x1_n; x2<=x2_n; x3<=x3_n; x4<=x4_n;
                        
                        if (is_hash || mode_sel == 2'b10) begin
                            state <= SQUEEZE;
                            valid_out <= 1;
                            ready <= 1;
                            data_out_0 <= x0_n;
                            if (mode_sel == 2'b11) data_out_1 <= 64'b0;
                            else                   data_out_1 <= x1_n;
                        end
                        else begin
                            tag <= { x3_n ^ key_reg[127:64], x4_n ^ key_reg[63:0] };
                            state <= DONE;
                        end
                        round_cnt <= 0;
                    end else begin
                        x0<=x0_n;
                        x1<=x1_n; x2<=x2_n; x3<=x3_n; x4<=x4_n;
                        round_cnt <= round_cnt + 1;
                    end
                end

                DONE: begin
                    ready <= 1;
                    if (is_hash || mode_sel == 2'b10) valid_out <= 0; 
                    else valid_out <= 1;
                    
                    if (!start) state <= IDLE;
                end
            endcase
        end
    end
endmodule