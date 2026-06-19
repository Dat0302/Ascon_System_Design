module ascon_all_wishbone_wrapper (
    input  wire        wb_clk_i,
    input  wire        wb_rst_i,
    input  wire        wb_cyc_i,
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [6:0]  wb_adr_i,
    input  wire [31:0] wb_dat_i,
    output reg  [31:0] wb_dat_o,
    output reg         wb_ack_o,
    output wire        irq_o
);

    // =========================================================================
    // 1. DEFINITIONS & REGISTERS
    // =========================================================================
    localparam [3:0]
        WR_IDLE         = 4'd0,
        WR_INIT         = 4'd1,
        WR_WAIT_INIT    = 4'd2,
        WR_READY        = 4'd3,
        WR_SEND_DATA    = 4'd4,
        WR_WAIT_PROC    = 4'd5,
        WR_OUTPUT_VALID = 4'd6,
        WR_TAG_VALID    = 4'd7,
        WR_WAIT_TAG_GEN = 4'd8,
        WR_ERROR        = 4'd15;

    reg [3:0] wrapper_state;

    // Word Offset Definitions (wb_adr_i[6:2])
    localparam IDX_CTRL         = 5'h00;
    localparam IDX_CONFIG       = 5'h01;
    localparam IDX_T_LENGTH     = 5'h02;
    
    // Data In Blocks
    localparam IDX_DATA_IN_0_L  = 5'h04; localparam IDX_DATA_IN_0_H  = 5'h05; 
    localparam IDX_DATA_IN_1_L  = 5'h06; localparam IDX_DATA_IN_1_H  = 5'h07;
    localparam IDX_DATA_IN_2_L  = 5'h08; localparam IDX_DATA_IN_2_H  = 5'h09;
    localparam IDX_DATA_IN_3_L  = 5'h0A; localparam IDX_DATA_IN_3_H  = 5'h0B;

    // Data Out Blocks
    localparam IDX_DATA_OUT_0_L = 5'h0C; localparam IDX_DATA_OUT_0_H = 5'h0D;
    localparam IDX_DATA_OUT_1_L = 5'h0E; localparam IDX_DATA_OUT_1_H = 5'h0F;

    // Key, Nonce, Tag Registers
    localparam IDX_KEY_0        = 5'h10;
    localparam IDX_NONCE_0      = 5'h14;
    localparam IDX_TAG_0        = 5'h18;

    // Internal Storage Registers
    reg [127:0] reg_key;
    reg [127:0] reg_nonce;
    reg [31:0]  reg_t_length;
    reg [63:0]  reg_data_in_0, reg_data_in_1, reg_data_in_2, reg_data_in_3;
    
    reg [63:0]  reg_data_out_0_buf, reg_data_out_1_buf;
    reg [127:0] reg_tag_buf;

    // Configuration Registers
    reg [1:0]   reg_mode_sel;
    reg         reg_is_ad;
    reg         reg_last;
    reg         reg_decrypt;
    reg         reg_ad_empty;

    // Software Handshake Pulse Flags
    reg sw_start_req;       
    reg sw_data_send_req;   
    reg sw_output_ack;
    reg sw_tag_ack;         
    
    // Status Flags for CPU
    reg output_buffered;    
    reg tag_buffered;       
    reg error_flag;

    // Core Interconnect Signals
    reg  core_start;
    reg  core_data_valid;
    wire core_ready;
    wire core_valid_out;
    wire [63:0]  core_data_out_0, core_data_out_1;
    wire [127:0] core_tag;
    
    // Timeout counter
    reg [15:0] timeout_counter;
    parameter TIMEOUT_MAX = 16'hFFFF;

    assign irq_o = tag_buffered;

    // Mode helpers
    wire is_aead = (reg_mode_sel == 2'b00);
    wire is_hash = (reg_mode_sel == 2'b11);
    wire is_prf  = (reg_mode_sel == 2'b10);
    wire is_mac  = (reg_mode_sel == 2'b01);

    // =========================================================================
    // 2. INSTANTIATE ASCON CORE
    // =========================================================================
    ascon_all u_core (
        .clk(wb_clk_i),
        .rst_n(~wb_rst_i),
        .start(core_start),
        .mode_sel(reg_mode_sel),
        .key(reg_key),
        .nonce(reg_nonce),
        .t_length(reg_t_length),
        .data_in_0(reg_data_in_0),
        .data_in_1(reg_data_in_1),
        .data_in_2(reg_data_in_2),
        .data_in_3(reg_data_in_3),
        .data_valid(core_data_valid),
        .last_block(reg_last),
        .decrypt_mode(reg_decrypt),
        .is_ad_phase(reg_is_ad),
        .ad_empty(reg_ad_empty),
        
        .data_out_0(core_data_out_0), 
        .data_out_1(core_data_out_1), 
        .tag(core_tag),
        .valid_out(core_valid_out), 
        .ready(core_ready)
    );

    // =========================================================================
    // 3. MAIN STATE MACHINE (FSM)
    // =========================================================================
    always @(posedge wb_clk_i or posedge wb_rst_i) begin
        if (wb_rst_i) begin
            wrapper_state       <= WR_IDLE;
            core_start          <= 0;
            core_data_valid     <= 0;
            output_buffered     <= 0;
            tag_buffered        <= 0;
            error_flag          <= 0;
            timeout_counter     <= 0;
            reg_data_out_0_buf  <= 0;
            reg_data_out_1_buf  <= 0;
            reg_tag_buf         <= 0;
        end else begin
            core_start          <= 0;
            core_data_valid     <= 0;
            
            case (wrapper_state)
                WR_IDLE: begin
                    output_buffered <= 0;
                    tag_buffered    <= 0;
                    error_flag      <= 0;
                    if (sw_start_req) wrapper_state <= WR_INIT;
                end

                WR_INIT: begin
                    core_start    <= 1;
                    wrapper_state <= WR_WAIT_INIT;
                    timeout_counter <= 0;
                end

                WR_WAIT_INIT: begin
                    if (core_ready) begin
                        wrapper_state <= WR_READY;
                    end else if (timeout_counter >= TIMEOUT_MAX) begin
                        error_flag    <= 1;
                        wrapper_state <= WR_ERROR;
                    end else begin
                        timeout_counter <= timeout_counter + 1;
                    end
                end

                WR_READY: begin
                    if (sw_data_send_req && core_ready) begin
                        wrapper_state <= WR_SEND_DATA;
                    end
                end

                WR_SEND_DATA: begin
                    core_data_valid <= 1;
                    wrapper_state   <= WR_WAIT_PROC;
                    timeout_counter <= 0;
                end

					 WR_WAIT_PROC: begin
                    // ĐÃ SỬA: Bỏ qua 1 nhịp Clock đầu tiên để Core kịp hạ cờ valid_out cũ xuống!
                    if (timeout_counter == 0) begin
                        timeout_counter <= 1;
                    end
                    // Sau 1 nhịp, khi các cờ đã ổn định, Wrapper mới bắt đầu kiểm tra
                    else if (core_valid_out) begin
                        reg_data_out_0_buf <= core_data_out_0;
                        reg_data_out_1_buf <= core_data_out_1;
                        output_buffered    <= 1;
                        wrapper_state      <= WR_OUTPUT_VALID;
                        timeout_counter    <= 0;
                    end 
                    else if (core_ready) begin
                        if (is_aead && reg_is_ad) begin
                            wrapper_state   <= WR_READY;
                        end
                        else if (is_mac) begin
                            if (reg_last) wrapper_state <= WR_WAIT_TAG_GEN; 
                            else wrapper_state <= WR_READY; 
                        end
                        else if (is_prf || is_hash) begin
                            if (!reg_last) wrapper_state <= WR_READY;
                            else wrapper_state <= WR_IDLE;
                        end
                        timeout_counter <= 0;
                    end 
                    else begin
                        if (timeout_counter >= TIMEOUT_MAX) begin
                            error_flag    <= 1;
                            wrapper_state <= WR_ERROR;
                        end else timeout_counter <= timeout_counter + 1;
                    end
                end
					WR_OUTPUT_VALID: begin
                    if (sw_output_ack) begin
                        output_buffered <= 0;
                        if (reg_last && (is_aead || is_mac)) begin
                            wrapper_state <= WR_WAIT_TAG_GEN;
                        end else if (reg_last && (is_hash || is_prf)) begin
                            
                            // ĐÃ SỬA: Chỉ về IDLE khi Core thực sự xong (DONE, valid_out=0)
                            if (core_ready && !core_valid_out) wrapper_state <= WR_IDLE;
                            else wrapper_state <= WR_READY;
                            // -------------------------------------------------------------
                            
                        end else begin
                            wrapper_state <= WR_READY;
                        end
                        timeout_counter <= 0;
                    end
                end	

                // ĐÃ SỬA: Đợi tín hiệu liên lạc ổn định tuyệt đối từ Core rồi mới chốt dữ liệu Tag
                WR_WAIT_TAG_GEN: begin
                    if (core_ready || core_valid_out) begin
                        reg_tag_buf   <= core_tag;         // Copy dữ liệu tĩnh an toàn từ đường dây
                        tag_buffered  <= 1;                // Báo cờ STATUS_TAG_VALID lên CPU
                        wrapper_state <= WR_TAG_VALID;     // Chuyển tiếp trạng thái
                        timeout_counter <= 0;
                    end 
                    else begin
                        if (timeout_counter >= TIMEOUT_MAX) begin
                            error_flag    <= 1;
                            wrapper_state <= WR_ERROR;
                        end else timeout_counter <= timeout_counter + 1;
                    end
                end

                WR_TAG_VALID: begin
                    if (sw_tag_ack) begin
                        tag_buffered  <= 0;
                        wrapper_state <= WR_IDLE;
                    end
                end

                WR_ERROR: begin
                    error_flag <= 1;
                end
                
                default: wrapper_state <= WR_IDLE;
            endcase
        end
    end

    // =========================================================================
    // 4. WISHBONE INTERFACE (WRITE CYCLES)
    // =========================================================================
    always @(posedge wb_clk_i or posedge wb_rst_i) begin
        if (wb_rst_i) begin
            wb_ack_o         <= 0;
            reg_key          <= 0;
            reg_nonce        <= 0;
            reg_t_length     <= 0;
            reg_data_in_0    <= 0;
            reg_data_in_1    <= 0;
            reg_data_in_2    <= 0;
            reg_data_in_3    <= 0;
            reg_mode_sel     <= 2'b00;
            reg_is_ad        <= 0;
            reg_last         <= 0;
            reg_decrypt      <= 0;
            reg_ad_empty     <= 0;
            sw_start_req     <= 0;
            sw_data_send_req <= 0;
            sw_output_ack    <= 0;
            sw_tag_ack       <= 0;
        end else begin
            sw_start_req     <= 0;
            sw_data_send_req <= 0;
            sw_output_ack    <= 0;
            sw_tag_ack       <= 0;
            wb_ack_o         <= 0;

            if (wb_cyc_i && wb_stb_i && !wb_ack_o) begin
                wb_ack_o <= 1;
                if (wb_we_i) begin
                    case (wb_adr_i[6:2])
                        IDX_CTRL: begin
                            if (wb_dat_i[0]) sw_start_req     <= 1;
                            if (wb_dat_i[1]) sw_data_send_req <= 1;
                            if (wb_dat_i[2]) sw_output_ack    <= 1;
                            if (wb_dat_i[3]) sw_tag_ack       <= 1;
                        end
                        IDX_CONFIG: begin
                            reg_mode_sel <= wb_dat_i[1:0];
                            reg_is_ad    <= wb_dat_i[2];
                            reg_last     <= wb_dat_i[3];
                            reg_decrypt  <= wb_dat_i[4];
                            reg_ad_empty <= wb_dat_i[5];
                        end
                        IDX_T_LENGTH: begin
                            reg_t_length <= wb_dat_i;
                        end
                        
                        IDX_DATA_IN_0_L: reg_data_in_0[31:0]  <= wb_dat_i;
                        IDX_DATA_IN_0_H: reg_data_in_0[63:32] <= wb_dat_i;
                        IDX_DATA_IN_1_L: reg_data_in_1[31:0]  <= wb_dat_i;
                        IDX_DATA_IN_1_H: reg_data_in_1[63:32] <= wb_dat_i;
                        IDX_DATA_IN_2_L: reg_data_in_2[31:0]  <= wb_dat_i;
                        IDX_DATA_IN_2_H: reg_data_in_2[63:32] <= wb_dat_i;
                        IDX_DATA_IN_3_L: reg_data_in_3[31:0]  <= wb_dat_i;
                        IDX_DATA_IN_3_H: reg_data_in_3[63:32] <= wb_dat_i;

                        5'h10: reg_key[127:96] <= wb_dat_i;
                        5'h11: reg_key[95:64]  <= wb_dat_i;
                        5'h12: reg_key[63:32]  <= wb_dat_i;
                        5'h13: reg_key[31:0]   <= wb_dat_i;

                        5'h14: reg_nonce[127:96] <= wb_dat_i;
                        5'h15: reg_nonce[95:64]  <= wb_dat_i;
                        5'h16: reg_nonce[63:32]  <= wb_dat_i;
                        5'h17: reg_nonce[31:0]   <= wb_dat_i;
                        
                        default: ;
                    endcase
                end
            end
        end
    end

    // =========================================================================
    // 5. WISHBONE INTERFACE (READ CYCLES)
    // =========================================================================
    always @(*) begin
        wb_dat_o = 32'd0;
        if (wb_cyc_i && wb_stb_i && !wb_we_i) begin
            case (wb_adr_i[6:2])
                IDX_CTRL: begin
                    wb_dat_o[0] = (wrapper_state == WR_READY);
                    wb_dat_o[1] = output_buffered; 
                    wb_dat_o[2] = tag_buffered;
                    wb_dat_o[3] = (wrapper_state != WR_IDLE && 
                                   wrapper_state != WR_READY &&
                                   wrapper_state != WR_OUTPUT_VALID &&
                                   wrapper_state != WR_TAG_VALID);
                    wb_dat_o[4] = error_flag;
                end
                IDX_CONFIG: begin
                    wb_dat_o[1:0] = reg_mode_sel;
                    wb_dat_o[2]   = reg_is_ad;
                    wb_dat_o[3]   = reg_last;
                    wb_dat_o[4]   = reg_decrypt;
                    wb_dat_o[5]   = reg_ad_empty;
                end
                IDX_T_LENGTH: begin
                    wb_dat_o = reg_t_length;
                end
                
                IDX_DATA_OUT_0_L: wb_dat_o = reg_data_out_0_buf[31:0];
                IDX_DATA_OUT_0_H: wb_dat_o = reg_data_out_0_buf[63:32];
                
                IDX_DATA_OUT_1_L: wb_dat_o = reg_data_out_1_buf[31:0];
                IDX_DATA_OUT_1_H: wb_dat_o = reg_data_out_1_buf[63:32];

                5'h18: wb_dat_o = reg_tag_buf[127:96];
                5'h19: wb_dat_o = reg_tag_buf[95:64];
                5'h1A: wb_dat_o = reg_tag_buf[63:32];
                5'h1B: wb_dat_o = reg_tag_buf[31:0];
                
                default: wb_dat_o = 32'd0;
            endcase
        end
    end

endmodule