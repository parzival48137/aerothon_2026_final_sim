%% Day 3: Fuzzy Logic Energy Management System (EMS) - NO TOOLBOX VERSION


clear; clc;
fprintf('%s\n', repmat('*',1,78));
fprintf('* NOTE: This script runs a PROVISIONAL 60kW/15kWh/100km design point.  *\n');
fprintf('* It predates the altitude-derating fix (FIX 4) and does NOT reflect  *\n');
fprintf('* the current locked design (90kW/50km, Phase 4A-4C). The fuzzy_ems() *\n');
fprintf('* control law itself IS current and reused unchanged in every later   *\n');
fprintf('* phase - only the design point (engine/battery/radius) is historical.*\n');
fprintf('%s\n\n', repmat('*',1,78));

%% ================= FUZZY EMS SANITY CHECK =================
fprintf('Fuzzy EMS sanity check (output: -100=max discharge/assist, +100=max charge):\n');
fprintf('  SoC=20%% -> BatteryAction=%+.1f\n', fuzzy_ems(20));
fprintf('  SoC=50%% -> BatteryAction=%+.1f\n', fuzzy_ems(50));
fprintf('  SoC=90%% -> BatteryAction=%+.1f\n', fuzzy_ems(90));

%% ================= VEHICLE / SYSTEM ASSUMPTIONS (same as Day 2 v2) =================
fuel_mass_kg    = 120;
SFC             = 0.35;
engine_rated_kW = 60;

battery_cap_kWh = 15;
SoC_min         = 0.20;
SoC_max         = 1.00;
SoC_init        = 1.00;
elec_eff        = 0.90;

P_takeoff = 60 + 60;
P_climb   = 89.29;
P_cruise  = 51.89;
P_loiter  = 29.59;
P_landing = 26.20;

cruise_speed_kmh = 250;
operational_radius_km = 100;
t_cruise_leg = (operational_radius_km/cruise_speed_kmh)*3600;

ROC = 5; h_cruise = 5000;
t_climb = h_cruise/ROC;
t_takeoff = 15;
t_landing = 5*60;

P_cruise_engine = min(P_cruise, engine_rated_kW);
cruiseback_fuel_reserve_kg = (P_cruise_engine*(t_cruise_leg/3600))*SFC;
P_landing_engine = min(P_landing, engine_rated_kW);
landing_fuel_reserve_kg = (P_landing_engine*(t_landing/3600))*SFC;
total_reserve_kg = cruiseback_fuel_reserve_kg + landing_fuel_reserve_kg;

%% ================= SIMULATION =================
dt = 1;
fuel_kg = fuel_mass_kg;
SoC = SoC_init;
battery_kWh_remaining = SoC*battery_cap_kWh;

time_log=0; fuel_log=fuel_kg; SoC_log=SoC; assist_log=0; quiet_log=0; phase_log={'Start'};
t_total=0;
phase_durations = struct();
phase_fuel_used = struct();

phase_order = {'takeoff','climb','cruise_out','loiter','cruise_back','landing'};
phase_names_disp = struct('takeoff','Takeoff','climb','Climb','cruise_out','Cruise-Out', ...
    'loiter','Loiter','cruise_back','Cruise-Back','landing','Landing');
phase_P = struct('takeoff',P_takeoff,'climb',P_climb,'cruise_out',P_cruise, ...
    'loiter',P_loiter,'cruise_back',P_cruise,'landing',P_landing);
phase_dur_fixed = struct('takeoff',t_takeoff,'climb',t_climb,'cruise_out',t_cruise_leg, ...
    'cruise_back',t_cruise_leg,'landing',t_landing);

for p = 1:length(phase_order)
    pname = phase_order{p};
    P_demand = phase_P.(pname);
    phase_start_time = t_total;
    phase_start_fuel = fuel_kg;

    if strcmp(pname, 'loiter')
    
      
        QUIET_PERIOD   = 3600;  % s, trigger a quiet window every hour
        QUIET_DUR      = 600;   % s, each quiet window lasts 10 min
        QUIET_MIN_SOC  = 0.35;  % don't start a quiet window below this SoC

        spare_capacity_kW = engine_rated_kW - P_demand;
        loiter_start_time = t_total;
        quiet_windows_completed = 0;
        quiet_time_total = 0;
        in_quiet_window = false;
        last_slot_idx = -1;      % which hourly slot we last made a decision for
        allow_this_window = false; % locked decision for the current slot

        while fuel_kg > total_reserve_kg
            time_in_loiter = t_total - loiter_start_time;
            current_slot_idx = floor(time_in_loiter / QUIET_PERIOD);
            due_for_quiet = mod(time_in_loiter, QUIET_PERIOD) < QUIET_DUR;

            % Decide ONCE per slot (at the moment a new slot begins) -
            % this is what prevents chattering. Without this lock, the
            % SoC safety check would flicker on/off every second whenever
            % SoC hovered near the threshold mid-window.
            if current_slot_idx ~= last_slot_idx
                last_slot_idx = current_slot_idx;
                allow_this_window = (SoC > QUIET_MIN_SOC);
            end

            if due_for_quiet && allow_this_window
                % --- Quiet mode: engine off, battery covers full demand ---
                P_engine = 0;
                P_battery_net = P_demand;
                is_quiet = 1;
                if ~in_quiet_window
                    in_quiet_window = true;
                end
            else
                if in_quiet_window
                    quiet_windows_completed = quiet_windows_completed + 1;
                    in_quiet_window = false;
                end
                % --- Normal continuous fuzzy EMS ---
                battery_action = fuzzy_ems(SoC*100);
                if battery_action >= 0
                    P_charge = (battery_action/100) * spare_capacity_kW;
                    P_engine = P_demand + P_charge;
                    P_battery_net = -P_charge;
                else
                    discharge_frac = -battery_action/100;
                    P_batt_discharge = discharge_frac * P_demand;
                    P_engine = P_demand - P_batt_discharge;
                    P_battery_net = P_batt_discharge;
                end
                is_quiet = 0;
            end

            fuel_burn = (P_engine*dt/3600)*SFC;
            fuel_kg = fuel_kg - fuel_burn;

            if P_battery_net >= 0
                batt_change = -(P_battery_net*dt/3600)/elec_eff;
            else
                batt_change = (-P_battery_net*dt/3600)*elec_eff;
            end
            battery_kWh_remaining = min(max(battery_kWh_remaining+batt_change, SoC_min*battery_cap_kWh), SoC_max*battery_cap_kWh);
            SoC = battery_kWh_remaining/battery_cap_kWh;

            if is_quiet
                quiet_time_total = quiet_time_total + dt;
            end

            t_total = t_total+dt;
            time_log(end+1)=t_total; fuel_log(end+1)=fuel_kg; SoC_log(end+1)=SoC;
            assist_log(end+1)=P_battery_net; quiet_log(end+1)=is_quiet; phase_log{end+1}='Loiter';
        end

        fprintf('  -> Quiet-mode windows completed: %d | Total quiet time: %.1f min (%.1f%% of loiter)\n', ...
            quiet_windows_completed, quiet_time_total/60, 100*quiet_time_total/(t_total-phase_start_time));
    else
        if P_demand <= engine_rated_kW
            P_engine = P_demand; P_battery = 0;
            P_surplus_to_charge = (engine_rated_kW - P_demand)*0.5;
        else
            P_engine = engine_rated_kW; P_battery = P_demand - engine_rated_kW;
            P_surplus_to_charge = 0;
        end
        n_steps = round(phase_dur_fixed.(pname)/dt);
        for k = 1:n_steps
            fuel_burn = (P_engine*dt/3600)*SFC;
            fuel_kg = fuel_kg - fuel_burn;
            batt_change = -(P_battery*dt/3600)/elec_eff + (P_surplus_to_charge*dt/3600)*elec_eff;
            battery_kWh_remaining = min(max(battery_kWh_remaining+batt_change, SoC_min*battery_cap_kWh), SoC_max*battery_cap_kWh);
            SoC = battery_kWh_remaining/battery_cap_kWh;
            t_total = t_total+dt;
            time_log(end+1)=t_total; fuel_log(end+1)=fuel_kg; SoC_log(end+1)=SoC;
            assist_log(end+1)=0; quiet_log(end+1)=0; phase_log{end+1}=phase_names_disp.(pname);
        end
    end

    phase_durations.(pname) = t_total - phase_start_time;
    phase_fuel_used.(pname) = phase_start_fuel - fuel_kg;
    fprintf('%-12s duration: %8.1f s (%6.2f min) | fuel used: %6.2f kg | end SoC: %5.1f%%\n', ...
        phase_names_disp.(pname), phase_durations.(pname), phase_durations.(pname)/60, ...
        phase_fuel_used.(pname), SoC*100);
end

%% ================= RESULTS =================
total_endurance_hr = t_total/3600;
loiter_hr = phase_durations.loiter/3600;
total_quiet_min = sum(quiet_log)*dt/60;

fprintf('\n=== TOTAL MISSION DURATION (Fuzzy EMS): %.2f hours ===\n', total_endurance_hr);
fprintf('=== TIME ON STATION (Loiter): %.2f hours (%.0f%% of mission) ===\n', ...
    loiter_hr, 100*phase_durations.loiter/t_total);
fprintf('=== TOTAL QUIET-MODE TIME: %.1f minutes (%.1f%% of loiter) ===\n', ...
    total_quiet_min, 100*total_quiet_min/(loiter_hr*60));

% --- Compare against Day 2 v2 fixed-split baseline ---
baseline_total_hr = 10.70;
baseline_loiter_hr = 9.54;
fprintf('\n--- Comparison vs Fixed-Split Baseline (Day 2 v2) ---\n');
fprintf('Baseline total:  %.2f h  |  Fuzzy EMS total:  %.2f h  |  Delta: %+.2f h (%+.1f%%)\n', ...
    baseline_total_hr, total_endurance_hr, total_endurance_hr-baseline_total_hr, ...
    100*(total_endurance_hr-baseline_total_hr)/baseline_total_hr);
fprintf('Baseline loiter: %.2f h  |  Fuzzy EMS loiter: %.2f h  |  Delta: %+.2f h (%+.1f%%)\n', ...
    baseline_loiter_hr, loiter_hr, loiter_hr-baseline_loiter_hr, ...
    100*(loiter_hr-baseline_loiter_hr)/baseline_loiter_hr);

rustom1_hr = 10;
fprintf('\n--- Benchmark: DRDO Rustom-1: %.0f h --- Fuzzy EMS result: %.1f%% of benchmark\n', ...
    rustom1_hr, 100*total_endurance_hr/rustom1_hr);

fprintf('\n%s\n', repmat('-',1,78));
fprintf('REMINDER: the fuzzy_ems() control law validated above IS the current,\n');
fprintf('unchanged logic used throughout the project. The 60kW/15kWh/100km\n');
fprintf('design point it was tested at here is PROVISIONAL - for the current\n');
fprintf('validated design (90kW/50km, altitude-derated, optimized battery),\n');
fprintf('see Phase4A_Propulsion_Sizing.m / Phase4B_Integrated_PowerCore_Optimization.m\n');
fprintf('/ Phase4C_Propulsion_Redundancy.m, which call this same control law.\n');
fprintf('%s\n', repmat('-',1,78));

%% ================= PLOTS =================
figure('Name','Day 3 [SUPERSEDED design point - EMS logic itself is current]: Fuzzy EMS + Quiet Windows');

subplot(5,1,1);
plot(time_log/60, fuel_log, 'b-', 'LineWidth',1.5); grid on;
xlabel('Time (min)'); ylabel('Fuel (kg)'); title('Fuel Consumption Over Mission');

subplot(5,1,2);
plot(time_log/60, SoC_log*100, 'r-', 'LineWidth',1.5); grid on;
xlabel('Time (min)'); ylabel('Battery SoC (%)'); title('Battery SoC Over Mission');
yline(SoC_min*100, '--k', 'Min SoC limit');

subplot(5,1,3);
plot(time_log/60, assist_log, 'm-', 'LineWidth',1.5); grid on;
xlabel('Time (min)'); ylabel('Battery Power (kW, +discharge/-charge)');
title('Net Battery Power Over Mission');
yline(0, '--k');

subplot(5,1,4);
area(time_log/60, quiet_log, 'FaceColor',[0.2 0.6 0.2], 'EdgeColor','none'); grid on;
ylim([0 1.2]);
xlabel('Time (min)'); ylabel('Quiet Mode (1=active)');
title('Scheduled Quiet-Mode Windows (battery-only, engine off)');

subplot(5,1,5);
SoC_range = linspace(0,100,101);
assist_range = arrayfun(@fuzzy_ems, SoC_range);
plot(SoC_range, assist_range, 'g-', 'LineWidth', 2); grid on;
xlabel('Battery SoC (%)'); ylabel('BatteryAction (-100=discharge,+100=charge)');
title('Fuzzy Controller Rule Surface (SoC -> Battery Action)');

%% ================= LOCAL FUNCTIONS (must be at end of script file) =================
function y = trapmf(x, p)
    % Trapezoidal membership function, p = [a b c d]
    a=p(1); b=p(2); c=p(3); d=p(4);
    y = max(min(min((x-a)/max(b-a,eps), 1), (d-x)/max(d-c,eps)), 0);
end

function y = trimf(x, p)
    % Triangular membership function, p = [a b c]
    a=p(1); b=p(2); c=p(3);
    y = max(min((x-a)/max(b-a,eps), (c-x)/max(c-b,eps)), 0);
end

function battery_action = fuzzy_ems(SoC_pct)
    % --- Input membership degrees (SoC Low/Medium/High) ---
    % NOTE: widened and overlapped compared to the first version. With
    % non-overlapping Low/High zones (old: Low ends at 40, High starts
    % at 60), only the Medium rule could ever fire between 40-60% SoC,
    % and a lone symmetric rule always centroids to exactly zero - a
    % hard dead-band, regardless of output MF shape. Overlapping the
    % inputs lets Low/High contribute a small, asymmetric pull even near
    % the setpoint, so the controller stays genuinely reactive.
    muLow  = trapmf(SoC_pct, [0 0 30 60]);
    muMed  = trimf(SoC_pct,  [25 50 75]);
    muHigh = trapmf(SoC_pct, [40 70 100 100]);

    % --- Output universe: -100 (max discharge/assist) .. +100 (max charge) ---
    % NOTE: neutral zone narrowed from the first version. A wide neutral
    % band let the controller go fully passive once SoC settled near the
    % midpoint, making it behave identically to pure engine-only loiter.
    % Narrowing it keeps the controller ACTIVE near the setpoint, which
    % is what produces genuine battery cycling (and the tactical quiet-
    % mode windows that are the actual point of this EMS).
    x = linspace(-100,100,401);
    outCharge    = trimf(x, [0 50 100]);     % positive side - active when SoC Low
    outNeutral   = trimf(x, [-20 0 20]);      % narrow - only very close to setpoint
    outDischarge = trimf(x, [-100 -50 0]);   % negative side - active when SoC High

    % --- Rules (documented) ---
    % Rule 1: SoC Low    -> BatteryAction Charge     (recharge using spare engine capacity)
    % Rule 2: SoC Medium -> BatteryAction Neutral    (engine covers demand exactly)
    % Rule 3: SoC High   -> BatteryAction Discharge  (battery assists, saves fuel / enables quiet mode)
    agg = max( min(muLow, outCharge), max( min(muMed, outNeutral), min(muHigh, outDischarge) ) );

    % --- Centroid defuzzification ---
    if sum(agg) == 0
        battery_action = 0;
    else
        battery_action = sum(x .* agg) / sum(agg);
    end
end
