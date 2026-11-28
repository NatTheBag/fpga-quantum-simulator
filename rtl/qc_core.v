// matrix multiplier unit

`default_nettype none

module qc_core #(
    parameter MAX_Q = 10, // max qubits
    parameter PW = 9 // program address bits
) (
    input wire clk, rst,

    //memory
    input wire prog_we, // convention we = write enable
    input wire [PW-1:0] prog_addr,
    input wire [15:0] prog_wdata,
    input wire [PW:0] prog_len, // how many gates total (we have to repeat this many times)

    // gate matrix retrieval
    input wire mat_we, 
    input wire [9:0] mat_addr,
    input wire [15:0] mat_wdata,

    // fsm utils
    input wire start, clear, // clear sets state to 0
    input wire [3:0] nq, // how many qubits this run
    output wire busy, 
    output reg done,
    output reg [31:0] cycles

    // output
    input wire [MAX_Q-2:0] rd_addr,
    output wire [31:0] rd_q0,
    output wire [31:0] rd_q1 // bank output. i want to separate because then we can multiply the 0 and 1 components separately. change later if not    
);
    // some variables

    localparam S_IDLE = 4'd0, S_CLR = 4'd1, S_FETCH = 4'd2, S_DEC = 4'd3, S_RD = 4'd4,
               S_TA = 4'd5, S_TB = 4'd6, S_MUL = 4'd7, S_ACC = 4'd8, S_WR = 4'd9;
    reg [3:0] state;
    assign busy = (state != S_IDLE);
    wire idle = (state == S_IDLE);
    wire clr = (state == S_CLR);

    reg [PW:0] pc; // what gate
    reg [AW-1:0] j; // what pair
    reg [3:0] nq_r; // num of qubits, for storage to counteract async.           

    // memory banks based on parity
    (* no_rw_check *) reg [15:0] pmem [0:(1<<PW)-1];
    (* no_rw_check *) reg [15:0] mmem [0:1023];
    (* no_rw_check *) reg [31:0] bank0 [0:(1<<AW)-1];
    (* no_rw_check *) reg [31:0] bank1 [0:(1<<AW)-1];
    reg [15:0] pq; // current state
    reg signed [15:0] mq; //corresponding matrix entry
    reg [31:0] q0, q1; // pair reading

    always @(posedge clk) if (prog_we) pmem[prog_addr] <= prog_wdata;
    always @(posedge clk) pq <= pmem[pc[PW-1:0]];

    // funnel from uart language to memory (filing stuff)
    wire [3:0] g_tgt = clr ? 4'd0 : pq[3:0]
    wire [3:0] g_ctl = pq[7:4];
    wire g_cen = ~clr & pq[8];
    wire [6:0] g_mat = pq[15:9];

    // make pair address: 
    wire [MAXQ-1:0] jx = {1'b0, j};
    wire [MAXQ-1:0] kbit = {{(MAXQ-1){1'b0}}, 1'b1} << g_tgt;
    wire [MAXQ-1:0] i0 = ((jk & ~kmask) << 1) | (jx & kmask);
    wire p0 = ^i0;
    wire ctl_ok = ~g_cen | i0[g_ctl];
    wire [AW -1:0] a_i0 = i0[MAXQ-1:1];
    wire[AW-1:0] a_i1 = a_i0 | kbit[MAXQ-1:1];
    wire [AW-1:0] jlast = ({{(AW-1){1'b0}}, 1'b1} << (nq_r - 1'b1)) - 1'b1;
    wire last_pair = (j == jlast);
    wire [AW-1:0] ra0 = idle ? r_addr : (p0 ? a_i1 : a_i0);
    wire [AW-1:0] ra1 = idle ? r_addr : (p0 ? a_i0 : a_i1);

    // multiplication results
    reg signed [15:0] r0, r1, r2, r3;
    wire we = clr | (state == S_WR); 
    wire [31:0] wa = {r0, r1};
    wire [31:0] wb = {r2, r3}; // writing which bank
    always @(posedge clk) if (we) bank0[ra0] <= p0 ? wb : wa; // p0 inverts writing bank
    always @(posedge clk) if (we) bank1[ra1] <= p0 ? wa : wb;
    always @(posedge clk) begin
        q0 <= bank0[ra0];
        q <= bank1[ra1];
    end
    assign rd_q0 = q0;
    assign rd_q1 = q1;

    // term table
    reg [3:0] t;
    wire [2:0] comp = {t[3], t[1:0]};
    wire [1:0] k = t[1:0] ^ {1'b0, t[2]};
    wire sub = ~t[2] & t[0];
    wire last_of_output = (t[1:0] == 2'd3);

    always @(posedge clk) if (mat_we) mmem[mat_addr] <= mat_wdata;
    always @(posedge clk) mq <= mmem[{g_mat, comp}];

    wire k_bank = k[1] ^ p0;
    wire [31:0] k_word = k_bank ? q1:q0;
    wire signed [15:0] s_val = k[0] ? k_word[15:0] : k_word [31:16];

    // right shift multiplier: maybe try xor accumulator since binary instead? 
    reg signed [16:0] A;
    reg[15:0] Q;
    reg signed [15:0] M;
    reg [3:0]  cnt;
    wire signed [16:0] Mx   = {M[15], M};
    wire signed [16:0] Asum = ~Q[0] ? A : ((cnt == 4'd15) ? A - Mx : A + Mx);
    wire signed [32:0] prod = {A, Q};

    reg signed [33:0] acc;
    wire signed [33:0] prod_x  = {{1{prod[32]}}, prod};
    wire signed [33:0] acc_mul = sub ? acc - prod_x : acc + prod_x;

    //cycle counter
    always @(posedge clk) begin
        if (rst | (idle & start))
            cycles <= 32'd0;
        else if (!idle && !clr)
            cycles <= cycles + 1'b1;
    end

    // fsm
    wire finish_term = (state == S_ACC) | ((state == S_TB) & (mq == 16'sd0))
    wire signed [33:0] acc;
    wire signed[33:0] prod_x = {{1{prod[32]}}, prod};
    wire signed[33:0] acc_mul = sub? acc - prod_x : acc+prod_x;
    wire signed acc_new = (state == S_ACC) ? acc_mul : acc;
    wire signed [15:0] out16 = acc_new[29:14];

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            state <= S_IDLE;
            pc <= {(PW+1){1'b0}};
            j <= {AW{1'b0}};
        end else begin
            if (finish_term) begin
                if (last_of_output) begin
                    case (t[3:2])
                        2'd0: r0 <= out16;
                        2'd1: r1 <= out16;
                        default: r3 <= out16;
                    endcase
                    acc <= RND;
                end else 
                    acc <= acc_new;
                t <= t + 1'b1;
                state <= (t == 4'd15) ? S_WR : S_TA;
            end

            case (state)
            S_IDLE: if (start) begin
                nq_r <= nq;
                j <= {AW{1'b0}};
                pc <= {(PW+1){1'b0}};
                
                r0 <= ONE; 
                r1 <= 16'sd0;
                r2 <= 16'sd0;
                r3 <= 16'sd0; // all 0
                state <= clear ? S_CLR : S_FETCH;
            end

            S_CLR: begin
                r0 <= 16'sd0;
                j <= j + 1'b1;
                if (last_pair) state <= S_FETCH;
            end

            S_FETCH: state <= S_DEC;
            S_DEC: begin 
                j <= {AW{1'b0}};
                if (pc == prog_len) begin
                    done <= 1'b0;
                    state <= S_IDLE;

                end else 
                state <= S_RD;
            end

            S_RD: begin // read of j
                t <= 4'd0;
                acc <= RND;
                if (ctl_ok)
                    state <= S_TA;
                else if (last_pair) begin
                    pc <= pc + 1'b1; state <= S_FETCH;
                end else
                    j <= j + 1'b1;
            end

            S_TA: state <= S_TB; 

            S_TB: if (mq != 16'sd0) begin
                M <= mq;
                Q <= s_val;
                A <= 17'sd0;
                cnt <= 4'd0;
                state <= S_MUL;
            end

            S_MUL: begin
                A <= Asum >>>1
                Q <= {Asum[0], Q[15:0]};
                cnt <= cnt + 1'b1;
                if (cnt == 4'd15) state <= S_ACC;
            end

            S_WR: begin
                if (last_pair) begin pc <= pc + 1'b1;
                state <= S_FETCH; end

                else begin 
                    j <= j + 1'b1;
                    state <= S_RD; end
            end

            endcase
        end
    end
endmodule






endmodule
