
clear; clc;


S        = 10;      % wing area, m^2
AR       = 14;       % aspect ratio
e        = 0.8;      % Oswald efficiency
CD0      = 0.025;    % zero-lift drag coefficient
eta_prop = 0.80;     % propulsive efficiency
CL_max   = 1.4;      % assumed max usable CL before stall (clean wing, no flaps)
g        = 9.81;

MTOW     = 1000;     % kg
W        = MTOW * g; % Weight in N (assume constant for Day 1 baseline)

%% --- Define each mission phase ---

phases = {
    'Cruise',  69.44, 5000;
    'Climb',   41.67, 2500;
    'Loiter',  43.00, 4000;
    'Landing', 40.00, 0;
};


fprintf('%-10s %-8s %-8s %-10s %-10s %-8s %-8s\n', ...
    'Phase','V(m/s)','Alt(m)','P_aero(kW)','P_shaft(kW)','CL','CD');

results = struct();
for i = 1:size(phases,1)
    name = phases{i,1}; V = phases{i,2}; h = phases{i,3};
    [P_aero, P_shaft, D, CL, CD] = power_required(V, h, W, S, AR, e, CD0, eta_prop);

    fprintf('%-10s %-8.1f %-8.0f %-10.2f %-10.2f %-8.3f %-8.4f\n', ...
        name, V, h, P_aero, P_shaft, CL, CD);

    % --- Sanity check: warn if CL exceeds max usable lift coefficient ---
    if CL > CL_max
        fprintf(2, '  !! WARNING: %s CL = %.3f exceeds CL_max = %.2f -> near/at stall, increase V\n', ...
            name, CL, CL_max);
    end

    results.(name) = struct('V', V, 'h', h, 'P_aero_kW', P_aero, ...
        'P_shaft_kW', P_shaft, 'CL', CL, 'CD', CD);
end

%% --- Climb: add rate-of-climb power ---
ROC = 5; % m/s, assumed climb rate
[P_aero_climb, ~, ~, CL_climb, ~] = power_required(41.67, 2500, W, S, AR, e, CD0, eta_prop);
P_climb_total_kW = (P_aero_climb*1000 + W*ROC) / eta_prop / 1000;

fprintf('\nClimb total shaft power (incl. ROC of %.0f m/s): %.2f kW\n', ROC, P_climb_total_kW);

if CL_climb > CL_max
    fprintf(2, '  !! WARNING: Climb CL = %.3f exceeds CL_max = %.2f -> near/at stall\n', CL_climb, CL_max);
end


rho_sl = isa_density(0);
V_stall = sqrt( (2*W) / (rho_sl * S * CL_max) );
V_LOF = 1.2 * V_stall;   % liftoff speed

mu_roll = 0.025;          % rolling friction coefficient, typical paved runway
P_avail_takeoff_kW = 120; % combined engine+battery burst (documented Phase 1 assumption)

dt_gr = 0.05;
V_gr = 0; s_gr = 0; t_gr = 0;
V_log = V_gr; s_log = s_gr; t_log = t_gr;
while V_gr < V_LOF
    V_use = max(V_gr, 1.0); % avoid T=P/V singularity at V=0
    T_inst = (P_avail_takeoff_kW*1000) * eta_prop / V_use;
    T_inst = min(T_inst, 8000); % cap unrealistic low-speed thrust spike
    q_inst = 0.5 * rho_sl * V_gr^2;
    D_inst = CD0 * q_inst * S;   % ~zero lift pre-rotation, so CD ~= CD0 only
    a_inst = (T_inst - D_inst - mu_roll*MTOW*g) / MTOW;
    V_gr = V_gr + a_inst*dt_gr;
    s_gr = s_gr + V_gr*dt_gr;
    t_gr = t_gr + dt_gr;
    V_log(end+1) = V_gr; s_log(end+1) = s_gr; t_log(end+1) = t_gr;
end
ground_roll_distance_m = s_gr;
ground_roll_time_s = t_gr;

[P_aero_TO, P_shaft_TO, ~, CL_TO, ~] = power_required(V_LOF, 0, W, S, AR, e, CD0, eta_prop);
fprintf('\nStall speed (sea level): %.2f m/s\n', V_stall);
fprintf('Liftoff speed (1.2 x Vstall): %.2f m/s\n', V_LOF);
fprintf('Derived ground-roll distance: %.1f m\n', ground_roll_distance_m);
fprintf('Derived ground-roll time: %.2f s\n', ground_roll_time_s);
fprintf('  -> Validates earlier placeholder assumption (10-15s burst): %s\n', ...
    ternary(ground_roll_time_s>=8 && ground_roll_time_s<=20, 'CONFIRMED consistent', 'Placeholder was optimistic - use this derived value instead'));
fprintf('Takeoff steady-state shaft power (post-liftoff reference): %.2f kW\n', P_shaft_TO);
fprintf('Takeoff CL (post-liftoff): %.3f\n', CL_TO);

%% ================= VISUALIZATION =================
figure('Name','Phase 1: Aerodynamic Sizing & Power Validation', 'Position',[100 100 1100 750]);

% --- Plot 1: Power required per phase vs engine capacity ---
subplot(2,2,1);
phase_labels = {'Takeoff','Climb','Cruise','Loiter','Landing'};
phase_power = [P_avail_takeoff_kW, P_climb_total_kW, results.Cruise.P_shaft_kW, results.Loiter.P_shaft_kW, results.Landing.P_shaft_kW];
bar_colors = zeros(5,3);
engine_rated = 90; % updated from 60kW - altitude derating (Final_simulation.m FIX 4) showed 60kW insufficient at 5000m
for i=1:5
    if phase_power(i) > engine_rated
        bar_colors(i,:) = [0.85 0.33 0.10]; % orange-red: needs battery assist
    else
        bar_colors(i,:) = [0.20 0.55 0.85]; % blue: engine alone covers it
    end
end
b1 = bar(phase_power, 'FaceColor','flat');
b1.CData = bar_colors;
hold on;
yline(engine_rated, 'k--', 'LineWidth',1.5);
text(0.6, engine_rated+3, sprintf('Engine rated: %d kW', engine_rated), 'FontSize',9);
set(gca,'XTickLabel',phase_labels);
ylabel('Shaft Power (kW)');
title('Power Required by Phase (orange = battery assist needed)');
grid on;

% --- Plot 2: CL per phase vs stall limit ---
subplot(2,2,2);
phase_CL = [CL_TO, CL_climb, results.Cruise.CL, results.Loiter.CL, results.Landing.CL];
bar(phase_CL, 'FaceColor',[0.3 0.5 0.3]);
hold on;
yline(CL_max, 'r--', 'LineWidth',1.5);
text(0.6, CL_max+0.03, sprintf('CL_{max} = %.1f (stall limit)', CL_max), 'FontSize',9, 'Color','r');
set(gca,'XTickLabel',phase_labels);
ylabel('Lift Coefficient C_L');
title('Stall Margin Check by Phase');
ylim([0 CL_max*1.25]);
grid on;

% --- Plot 3: Ground-roll velocity & distance vs time ---
subplot(2,2,3);
yyaxis left;
plot(t_log, V_log, 'b-', 'LineWidth',1.8);
ylabel('Velocity (m/s)');
yyaxis right;
plot(t_log, s_log, 'r-', 'LineWidth',1.8);
ylabel('Distance (m)');
xlabel('Time (s)');
title(sprintf('Takeoff Ground Roll (t=%.1fs, s=%.0fm)', t_gr, s_gr));
grid on;

% --- Plot 4: Classic power-required-vs-speed curve at cruise altitude ---
subplot(2,2,4);
V_range = linspace(20, 100, 100);
P_curve = zeros(size(V_range));
for i=1:length(V_range)
    [~, P_curve(i), ~, ~] = power_required(V_range(i), 5000, W, S, AR, e, CD0, eta_prop);
end
plot(V_range, P_curve, 'b-', 'LineWidth',1.8);
hold on;
plot(69.44, results.Cruise.P_shaft_kW, 'ro', 'MarkerFaceColor','r', 'MarkerSize',8);
text(69.44+2, results.Cruise.P_shaft_kW, 'Cruise design point', 'FontSize',9);
[~, idx_min] = min(P_curve);
plot(V_range(idx_min), P_curve(idx_min), 'g^', 'MarkerFaceColor','g', 'MarkerSize',8);
text(V_range(idx_min)+2, P_curve(idx_min), sprintf('Min power speed: %.0f m/s', V_range(idx_min)), 'FontSize',9);
xlabel('Velocity (m/s)'); ylabel('Shaft Power Required (kW)');
title('Power Required vs Speed (at 5000m)');
grid on;

%% ================= FUNCTIONS =================
function rho = isa_density(h_m)
    T0 = 288.15; P0 = 101325; R = 287.05; L = 0.0065;
    T = T0 - L*h_m;
    P = P0 * (T/T0)^(9.80665/(R*L));
    rho = P / (R*T);
end

function [P_aero_kW, P_shaft_kW, D, CL, CD] = power_required(V_ms, h_m, W, S, AR, e, CD0, eta_prop)
    rho = isa_density(h_m);
    q = 0.5 * rho * V_ms^2;
    CL = W / (q * S);
    CD = CD0 + CL^2 / (pi * e * AR);
    D = CD * q * S;
    P_aero = D * V_ms;          % Watts
    P_shaft = P_aero / eta_prop;
    P_aero_kW = P_aero/1000;
    P_shaft_kW = P_shaft/1000;
end

function r = ternary(cond, a, b)
    if cond
        r = a;
    else
        r = b;
    end
end