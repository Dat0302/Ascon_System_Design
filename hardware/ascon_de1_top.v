module ascon_de1_top #(
    parameter GPIO_WIDTH = 32,
    parameter SPI_NUM_CHIP_SELECT = 1
) (
    input  wire [3:0]   KEY,         // DE1-SoC: 4 nút nhấn (Active-Low)
    input  wire         CLOCK_50,    // Xung nhịp 50MHz
    input  wire [9:0]   SW,          // DE1-SoC: 10 Công tắc
    output wire [9:0]   LEDR,        // DE1-SoC: 10 LED Đỏ
    inout  wire [35:0]  GPIO_0,      // Header GPIO
    
    // --- Giao tiếp UART ---
    input  wire         UART_RXD,
    output wire         UART_TXD,
    
    // --- 6 con LED 7 đoạn của DE1-SoC ---
    output wire [6:0]   HEX0,
    output wire [6:0]   HEX1,
    output wire [6:0]   HEX2,
    output wire [6:0]   HEX3,    
    output wire [6:0]   HEX4,    
    output wire [6:0]   HEX5     
);

    // Xử lý chống dội và tạo tín hiệu Reset/Halt
    reg reset_debounced;
    wire reset_internal;
    reg halt_debounced;
    wire halt_internal;

    always @(posedge CLOCK_50) begin
        reset_debounced <= ~KEY[0];  // Nhấn KEY0 để Reset toàn hệ thống
        halt_debounced  <= SW[0];    // Gạt SW0 để Halt CPU
    end 
  
    assign reset_internal = reset_debounced;
    assign halt_internal  = halt_debounced; 
  
    // Kết nối trạng thái ra LED Đỏ
    assign LEDR[9] = reset_internal;
    assign LEDR[8] = halt_internal;

    // Dây tín hiệu GPIO
    wire [GPIO_WIDTH-1:0] gpio_input;
    wire [GPIO_WIDTH-1:0] gpio_oe;
    wire [GPIO_WIDTH-1:0] gpio_output;

    // Nối tạm một số nút/switch vào ngõ vào GPIO để CPU có thể đọc
    assign gpio_input[0] = ~KEY[1];
    assign gpio_input[1] = ~KEY[2];
    assign gpio_input[2] = SW[1];
    assign gpio_input[3] = SW[2];

    // Nối ngõ ra GPIO xuống LED Đỏ (để theo dõi trạng thái bit)
    assign LEDR[0] = gpio_output[0];
    assign LEDR[1] = gpio_output[1];
    assign LEDR[2] = gpio_output[2];
    assign LEDR[3] = gpio_output[3];

    // =========================================================
    // KHỞI TẠO LÕI RVX MCU (Tích hợp ASCON)
    // =========================================================
    mcu #(
        .CLOCK_FREQUENCY      (50000000),         // Xung nhịp 50MHz
        .UART_BAUD_RATE       (9600),             // Baud UART 9600
        .MEMORY_SIZE          (32768),            // RAM 32KB
        .MEMORY_INIT_FILE     ("test_de1.hex"),   // File code C
        .GPIO_WIDTH           (GPIO_WIDTH),
        .SPI_NUM_CHIP_SELECT  (SPI_NUM_CHIP_SELECT)
    ) mcu_instance (
        .clk_i          (CLOCK_50),
        .rst_i          (reset_internal),
        .halt           (halt_internal),
        .uart_rx        (UART_RXD),                
        .uart_tx        (UART_TXD),                
        .gpio_input     (gpio_input),
        .gpio_oe        (gpio_oe),
        .gpio_output    (gpio_output),
        .sclk           (),
        .pico           (),
        .poci           (1'b0),
        .cs             ()
    );

    // =========================================================
    // KHỐI GIẢI MÃ LED 7 ĐOẠN (Chỉ lấy 24-bit thấp hiển thị ra 6 LED)
    // =========================================================
    led7 led_dut (
        .reset      (reset_internal),
        .hex_value  (gpio_output),  
        .HEX0       (HEX0), 
        .HEX1       (HEX1), 
        .HEX2       (HEX2), 
        .HEX3       (HEX3),  
        .HEX4       (HEX4),  
        .HEX5       (HEX5),  
        .HEX6       (),     // Bỏ trống vì DE1-SoC không có LED này
        .HEX7       ()      // Bỏ trống vì DE1-SoC không có LED này
    );

endmodule