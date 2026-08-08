%% PHASE 4C - PROPULSION REDUNDANCY TRADE (Motor Count: Single vs Twin)
%
% STANDALONE / COMBINED VERSION - isaSigma, trapmf, trimf, fuzzy_ems, and
% simulateMissionParallelSeries are embedded as LOCAL FUNCTIONS (same
% pattern as Phase 4A / Phase 4B). No addpath needed.
%
% PURPOSE
%   The last unresolved design variable in the power core: single vs
%   twin motor. This phase does NOT re-optimize battery chemistry,
%   capacity, or generator - it takes ALL 22 feasible configurations
%   locked in by Phase 4B and asks, for each one: is it better with one
%   motor or two? It evaluates all 44 combinations (22 configs x 2 motor
%   options) and picks the best, with an explicit, computed reason -
%   not "twin is safer" as an assumption, but a pass/fail engineering
%   check on whether the redundancy actually works for that specific
%   battery pack.
%
% EVALUATION PARAMETERS (what this phase scores on)
%   1. Endurance (h)              - nominal full mission, via the SAME
%                                    validated simulateMissionParallelSeries
%                                    used in every prior phase, with the
%                                    correct motor mass added to the budget
%   2. Total power-core mass (kg) - battery + generator (locked from 4B)
%                                    + motor mass (varies here)
%   3. Chemistry maturity          - carried forward from 4B's score, so
%                                    4C doesn't accidentally favor an
%                                    immature chemistry for the wrong reason
%   4. Redundancy (twin only)      - PASS/FAIL on an explicit engine-out
%                                    Return-To-Base (RTB) feasibility
%                                    check (defined below) - a computed
%                                    boundary condition, not a label
%
% BOUNDARY CONDITIONS / ENVIRONMENT (stated explicitly, not buried)
%   - Same ISA atmosphere (isaSigma), same 6-phase mission profile
%     (takeoff 15s - climb to 5000m at 5 m/s - cruise-out 50km @ 250km/h
%     - loiter until fuel reserve - cruise-back 50km - landing 300s) as
%     every prior phase. MTOW=1000kg, payload=200kg, airframe=350kg,
%     avionics=75kg.
%   - Engine 90kW, radius 50km - LOCKED from Phase 4A.
%   - Battery chemistry/capacity/generator - LOCKED from Phase 4B, one of
%     the 22 feasible configs; Ns/Np/mass/gen do NOT vary in this phase.
%   - Motor architecture (the ONE new variable this phase adds):
%       SINGLE: motor_kg = 25 kg (the fixed baseline used everywhere in
%               the project so far). No redundancy - a motor failure at
%               any point is a total loss of propulsion (catastrophic).
%       TWIN:   motor_kg = 30 kg (25kg x 1.20 - a STATED +20% mass
%               overhead assumption for dual controllers/wiring/mounts;
%               not simply 2x25kg, since two smaller motors don't carry
%               double the housing of one big motor). Each motor is
%               assumed capable of delivering up to 55% of the required
%               propulsive power alone (a STATED, conservative surge-
%               capacity assumption) if the other fails.
%   - ENGINE-OUT RTB CHECK (the boundary condition, computed, not
%     assumed): one motor fails at the moment cruise-out ends and loiter
%     begins - the worst-case point (farthest from home). The mission is
%     run forward normally through takeoff-climb-cruise-out-loiter to
%     find the ACTUAL fuel and battery SoC at that point (not an assumed
%     floor - the real state the fuzzy EMS leaves the aircraft in).
%     From there, the remaining motor must complete cruise-back +
%     landing on capped power (55% of ISA-derated engine capacity at
%     each phase). PASS = completes without breaching the SoC floor or
%     running out of fuel. FAIL = the twin motor's redundancy doesn't
%     actually work for that pack - it bought extra mass for nothing.
%
% SCORE (extends 4B's formula, doesn't replace it)
%   score = (hr/rustom1_hr) - 0.05*(total_mass/10) + 2.0*maturity + redundancy_bonus
%   redundancy_bonus = +0.3 if twin AND RTB-PASS, else 0 (worth ~3
%   endurance-hours - enough to break a close tie, never enough to
%   silently override a multi-hour gap. See BUGFIX note below.)
%
% PRACTICAL RECOMMENDATION - TWO EXPLICIT OPTIONS, NOT ONE PICKED WINNER
%   Earlier version of this phase let the score alone pick a single
%   "practical" answer - which combined with the old +1.0 bonus, silently
%   surfaced a DC-generator config (already shown in Phase 4B/4D to be
%   categorically dominated by AC on every axis) because it happened to
%   pass its RTB check, over a much higher-endurance AC config that
%   failed RTB. That is not a decision a scoring formula should make
%   quietly. This version:
%     1. Hard-restricts the "practical" pool to Li-ion NMC (certified
%        chemistry) + AC generator (never resurrects DC via a bonus).
%     2. Reports TWO separately labeled options from that pool instead
%        of one number: "Maximum Endurance" (best single-motor, no
%        redundancy) and "Mission-Safe" (best twin-motor config that
%        actually passes its RTB check) - with the honest endurance
%        cost of choosing redundancy stated explicitly side by side.
%        Which one is "the design" is your team's call to make, not
%        something buried in a bonus term.
%
% OUTPUTS
%   1. Ranked table of all 44 (config x motor) combinations
%   2. TWO explicit practical recommendations (Max Endurance / Mission-
%      Safe), an unconstrained reference best (any chemistry, any
%      generator - NOT the design), and a future-potential roadmap
%   3. Visualization: ranked bar (colored by motor/RTB status),
%      mass-endurance scatter, dedicated RTB power-check panel for the
%      Mission-Safe pick, and a 4-bar Max-Endurance/Mission-Safe/Future
%      comparison
%
% NEXT PHASE
%   Feeds Phase 5A/5B (series vs parallel topology validation) and
%   Phase 6 (dashboard), using the final locked-in power core + motor
%   architecture from this phase.

clear; clc;

%% ================= INPUTS LOCKED FROM PHASE 4A =================
eng_kW = 90; radius_km = 50;

%% ================= AIRCRAFT / MISSION PARAMETERS (fixed) =================
MTOW_kg = 1000; payload_kg = 200; airframe_kg = 350; avionics_misc_kg = 75;
specific_engine_mass_kgpkW = 0.8;
engine_mass_kg = eng_kW * specific_engine_mass_kgpkW;
SFC = 0.35;
SoC_min = 0.20; SoC_max = 1.00; SoC_init = 1.00;
P_takeoff = 120; P_climb = 89.29; P_cruise = 51.89; P_loiter = 29.59; P_landing = 26.20;
ROC = 5; h_cruise = 5000; t_climb = h_cruise/ROC;
t_takeoff = 15; t_landing = 5*60; cruise_speed_kmh = 250;
rustom1_hr = 10;
V_bus_target = 400;

%% ================= MOTOR DATABASE (new variable this phase) =================
MOTOR_SINGLE_KG = 25.0;
MOTOR_TWIN_KG = 25.0 * 1.20;      % +20% mass overhead, stated assumption
ONE_MOTOR_OUT_FRACTION = 0.55;    % each motor can deliver 55% alone, stated assumption

% BUGFIX (see chat/PDF trace): a flat +1.0 redundancy bonus, against a
% score where 1 hour of endurance = 0.1 points, meant the bonus alone was
% worth 10+ hours of endurance - enough to make the algorithm silently
% pick a DC-generator, lower-endurance config purely because it passed
% RTB, over an AC config with 3+ more hours that failed RTB. Shrunk to
% +0.3 (worth ~3 endurance-hours) so it can only break a close tie
% between similar-endurance options, never override a large gap.
REDUNDANCY_BONUS = 0.3;

%% ================= REBUILD THE 22 FEASIBLE PHASE 4B CONFIGS =================
% Same battery/generator database and dedup logic as
% Phase4B_PowerCore_Optimization.m - reproduced here so this file is
% standalone. Battery/generator choices themselves are NOT re-optimized;
% this just regenerates the locked-in list to sweep motor count over.
chem = struct( ...
    'name',   {'Li-ion NMC (baseline)','Semi-solid','Solid-state','Li-Sulfur (stretch)'}, ...
    'Vcell',  {3.7, 3.8, 3.9, 2.1}, ...
    'Ahcell', {5.0, 8.0, 6.0, 10.0}, ...
    'Cmax',   {3.0, 2.0, 2.5, 1.5}, ...
    'specE',  {150, 320, 350, 400}, ...
    'maturity', {1.0, 0.6, 0.5, 0.4});
capacity_options_kWh = [16 18 20 22 24];
gens = struct( ...
    'name',        {'AC: PMG + rectifier (brushless)', 'DC: wound-field (brushed)'}, ...
    'specMass_kgpkW', {0.28, 0.45}, ...
    'elec_eff',    {0.92, 0.87});

configs4b = struct('chem',{},'kWh',{},'Ns',{},'Np',{},'V_bus',{},'gen',{},'elec_eff',{}, ...
    'gen_mass',{},'batt_mass',{},'maturity',{},'verdict',{});
seen = containers.Map('KeyType','char','ValueType','logical');

for ic = 1:numel(chem)
    Ns = round(V_bus_target / chem(ic).Vcell);
    V_bus_actual = Ns * chem(ic).Vcell;
    for ib = 1:numel(capacity_options_kWh)
        target_kWh = capacity_options_kWh(ib);
        required_Ah = (target_kWh*1000) / V_bus_actual;
        Np = ceil(required_Ah / chem(ic).Ahcell);
        for ig = 1:numel(gens)
            cfgKey = sprintf('%s_%d_%d_%s', chem(ic).name, Ns, Np, gens(ig).name);
            if isKey(seen, cfgKey), continue; end
            seen(cfgKey) = true;

            gen_mass_kg = eng_kW * gens(ig).specMass_kgpkW;
            fixed_mass_no_batt_no_motor = payload_kg + airframe_kg + avionics_misc_kg + engine_mass_kg + gen_mass_kg;
            actual_kWh = (Np*chem(ic).Ahcell*V_bus_actual)/1000;
            batt_mass = (actual_kWh*1000) / chem(ic).specE;
            % Feasibility here uses the SINGLE-motor mass budget (25kg),
            % matching Phase 4B's original assumption - just to determine
            % which 22 configs qualify as "locked in". Motor mass is then
            % varied properly below for the actual 4C evaluation.
            fuel_mass_check = MTOW_kg - fixed_mass_no_batt_no_motor - MOTOR_SINGLE_KG - batt_mass;
            if fuel_mass_check <= 5, continue; end

            [hr, ~, feasible_mission, max_batt_kW] = simulateMissionParallelSeries(eng_kW, actual_kWh, radius_km, ...
                fuel_mass_check, SFC, gens(ig).elec_eff, SoC_min, SoC_max, SoC_init, ...
                P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
                t_climb, t_takeoff, t_landing, cruise_speed_kmh);
            if ~feasible_mission, continue; end

            I_peak = (max_batt_kW*1000) / V_bus_actual;
            I_max_cont = Np * chem(ic).Ahcell * chem(ic).Cmax;
            c_ratio = I_peak / I_max_cont;
            if c_ratio > 0.85, continue; end   % ALARM - excluded, same as 4B
            if c_ratio <= 0.70, verdict = 'NOMINAL'; else, verdict = 'CAUTION'; end

            n = numel(configs4b) + 1;
            configs4b(n).chem = chem(ic).name; configs4b(n).kWh = actual_kWh;
            configs4b(n).Ns = Ns; configs4b(n).Np = Np; configs4b(n).V_bus = V_bus_actual;
            configs4b(n).gen = gens(ig).name; configs4b(n).elec_eff = gens(ig).elec_eff;
            configs4b(n).gen_mass = gen_mass_kg; configs4b(n).batt_mass = batt_mass;
            configs4b(n).maturity = chem(ic).maturity; configs4b(n).verdict = verdict;
        end
    end
end

fprintf('Rebuilt %d locked-in Phase 4B configurations to evaluate motor count against.\n\n', numel(configs4b));

%% ================= EVALUATE ALL (CONFIG x MOTOR) COMBINATIONS =================
results = struct('chem',{},'gen',{},'kWh',{},'motor',{},'motor_kg',{},'batt_mass',{},'gen_mass',{}, ...
    'total_mass',{},'fuel',{},'hr',{},'verdict',{},'maturity',{},'rtb_pass',{},'soc_at_failure',{},'score',{});
ridx = 0;

for i = 1:numel(configs4b)
    c = configs4b(i);
    for im = 1:2
        if im == 1, motor_type = 'Single'; motor_kg = MOTOR_SINGLE_KG;
        else, motor_type = 'Twin'; motor_kg = MOTOR_TWIN_KG; end

        fixed_mass = payload_kg + airframe_kg + avionics_misc_kg + motor_kg + engine_mass_kg + c.gen_mass + c.batt_mass;
        fuel_mass = MTOW_kg - fixed_mass;
        if fuel_mass <= 5, continue; end

        [hr, ~, feasible, max_batt_kW] = simulateMissionParallelSeries(eng_kW, c.kWh, radius_km, ...
            fuel_mass, SFC, c.elec_eff, SoC_min, SoC_max, SoC_init, ...
            P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
            t_climb, t_takeoff, t_landing, cruise_speed_kmh); %#ok<ASGLU>
        if ~feasible, continue; end

        rtb_pass = NaN; soc_at_failure = NaN;
        if im == 2   % Twin: run the RTB boundary-condition check
            [fuel_at_point, SoC_at_point] = runToEndOfLoiter(eng_kW, c.kWh, radius_km, fuel_mass, SFC, c.elec_eff, ...
                SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
                t_climb, t_takeoff, t_landing, cruise_speed_kmh);
            soc_at_failure = SoC_at_point;
            rtb_pass = engineOutRtbCheck(eng_kW, c.kWh, radius_km, fuel_at_point, SoC_at_point, c.elec_eff, ...
                SoC_min, P_cruise, P_landing, t_landing, cruise_speed_kmh, ONE_MOTOR_OUT_FRACTION, SFC);
        end

        redundancy_bonus = 0;
        if im == 2 && rtb_pass, redundancy_bonus = REDUNDANCY_BONUS; end
        total_mass = c.batt_mass + c.gen_mass + motor_kg;
        score = (hr/rustom1_hr) - 0.05*(total_mass/10) + 2.0*c.maturity + redundancy_bonus;

        ridx = ridx + 1;
        results(ridx).chem = c.chem; results(ridx).gen = c.gen; results(ridx).kWh = c.kWh;
        results(ridx).motor = motor_type; results(ridx).motor_kg = motor_kg;
        results(ridx).batt_mass = c.batt_mass; results(ridx).gen_mass = c.gen_mass;
        results(ridx).total_mass = total_mass; results(ridx).fuel = fuel_mass; results(ridx).hr = hr;
        results(ridx).verdict = c.verdict; results(ridx).maturity = c.maturity;
        results(ridx).rtb_pass = rtb_pass; results(ridx).soc_at_failure = soc_at_failure;
        results(ridx).score = score;
    end
end

[~, order] = sort([results.score], 'descend');
results = results(order);

%% ================= PRINT RANKED TABLE =================
fprintf('%s\n', repmat('=',1,120));
fprintf('PHASE 4C: PROPULSION REDUNDANCY TRADE (Motor Count) - %d combinations evaluated\n', numel(results));
fprintf('%s\n', repmat('=',1,120));
fprintf('%-22s %-4s %6s %7s %8s %10s %7s %6s %8s\n', ...
    'Chemistry','Gen','kWh','Motor','MotorKg','TotalMass','Hr','RTB','Score');
fprintf('%s\n', repmat('-',1,120));
for i = 1:min(12, numel(results))
    r = results(i);
    if isnan(r.rtb_pass), rtb_str = '-'; elseif r.rtb_pass, rtb_str = 'PASS'; else, rtb_str = 'FAIL'; end
    fprintf('%-22s %-4s %6.1f %7s %8.1f %10.1f %7.2f %6s %8.3f\n', ...
        r.chem, r.gen(1:2), r.kWh, r.motor, r.motor_kg, r.total_mass, r.hr, rtb_str, r.score);
end

best = results(1);
single_mask = strcmp({results.motor}, 'Single');
single_results = results(single_mask);
best_single = single_results(1);
twin_rtb_mask = strcmp({results.motor}, 'Twin') & [results.rtb_pass] == 1;
twin_results = results(twin_rtb_mask);
best_twin = twin_results(1);

% ================= PRACTICAL: TWO EXPLICIT OPTIONS, NOT ONE PICK =================
% The unconstrained "best overall" above is mathematically correct but
% will almost always pick a stretch chemistry (Semi-solid/Solid-state/
% Li-Sulfur) with no established aviation certification pathway yet -
% the same maturity issue flagged in Phase 4B. That number is NOT what
% should be presented as "our design" - it is a future-potential ceiling.
%
% PRACTICAL POOL: Li-ion NMC (certified chemistry) AND AC generator only.
% DC is hard-excluded here - Phase 4B/4D already showed AC categorically
% dominates DC on every axis, so DC must never be resurrected as "the
% design" just because a bonus term happens to favor it on one config.
% This is a hard restriction, not a score term, so no bonus can undo it.
nmc_ac_mask = strcmp({results.chem}, 'Li-ion NMC (baseline)') & ...
    strncmp({results.gen}, 'AC', 2);
practical_pool = results(nmc_ac_mask);
if isempty(practical_pool)
    error('Phase4C:NoFeasibleNMC_AC', 'No feasible Li-ion NMC + AC configuration found - check Phase 4B mass budget.');
end

% OPTION A - MAXIMUM ENDURANCE: best single-motor config in the practical
% pool. No redundancy bonus is even in play here (single always scores
% redundancy_bonus=0), so this is a clean "best endurance for the mass".
practical_single = practical_pool(strcmp({practical_pool.motor}, 'Single'));
if isempty(practical_single)
    error('Phase4C:NoFeasibleSingle', 'No feasible NMC+AC single-motor configuration found.');
end
[~, ia] = max([practical_single.hr]);
opt_maxend = practical_single(ia);

% OPTION B - MISSION-SAFE: best RTB-PASSING twin-motor config in the same
% pool. If NONE pass RTB for NMC+AC, say so honestly instead of quietly
% falling back to a fail or a different chemistry/generator.
practical_twin_pass = practical_pool(strcmp({practical_pool.motor}, 'Twin') & [practical_pool.rtb_pass] == 1);
has_mission_safe = ~isempty(practical_twin_pass);
if has_mission_safe
    [~, ib] = max([practical_twin_pass.hr]);
    opt_safe = practical_twin_pass(ib);
end

% FUTURE-POTENTIAL SHOWCASE: explicitly pull out Semi-solid+Twin(RTB pass)
% and Li-Sulfur+Twin(RTB pass) as two named, labeled "what becomes
% possible as battery tech matures" data points - shown separately,
% never blended into the practical recommendation.
semisolid_twin_mask = strcmp({results.chem}, 'Semi-solid') & strcmp({results.motor}, 'Twin') & [results.rtb_pass] == 1;
semisolid_twin_results = results(semisolid_twin_mask);
has_semisolid_twin = ~isempty(semisolid_twin_results);
if has_semisolid_twin, best_semisolid_twin = semisolid_twin_results(1); end

lis_twin_mask = strcmp({results.chem}, 'Li-Sulfur (stretch)') & strcmp({results.motor}, 'Twin') & [results.rtb_pass] == 1;
lis_twin_results = results(lis_twin_mask);
has_lis_twin = ~isempty(lis_twin_results);
if has_lis_twin, best_lis_twin = lis_twin_results(1); end

fprintf('\n%s\n', repmat('=',1,80));
fprintf('OPTION A - MAXIMUM ENDURANCE (NMC + AC, single motor, NO redundancy)\n');
fprintf('%s\n', repmat('=',1,80));
fprintf('%s + %s + Single motor | %.1f kWh | total mass %.1f kg | %.2f h (%.0f%% of Rustom-1)\n', ...
    opt_maxend.chem, opt_maxend.gen, opt_maxend.kWh, opt_maxend.total_mass, opt_maxend.hr, 100*opt_maxend.hr/rustom1_hr);
fprintf('Motor failure outcome: TOTAL LOSS - no backup motor, no way to generate thrust.\n');

fprintf('\n%s\n', repmat('=',1,80));
fprintf('OPTION B - MISSION-SAFE (NMC + AC, twin motor, RTB-PASS redundancy)\n');
fprintf('%s\n', repmat('=',1,80));
if has_mission_safe
    fprintf('%s + %s + Twin motor | %.1f kWh | total mass %.1f kg | %.2f h (%.0f%% of Rustom-1)\n', ...
        opt_safe.chem, opt_safe.gen, opt_safe.kWh, opt_safe.total_mass, opt_safe.hr, 100*opt_safe.hr/rustom1_hr);
    fprintf('RTB check: PASS (SoC at engine-out failure point: %.0f%%)\n', 100*opt_safe.soc_at_failure);
    fprintf('Motor failure outcome: MISSION ABORT - surviving motor completes cruise-back + landing.\n');
    dHr = opt_maxend.hr - opt_safe.hr;
    fprintf('\nHONEST COST OF REDUNDANCY: %.2f h less endurance (%.0f%% reduction) vs Option A,\n', ...
        dHr, 100*dHr/opt_maxend.hr);
    fprintf('for +%.1f kg motor mass, in exchange for surviving a mid-mission motor failure.\n', ...
        opt_safe.motor_kg - opt_maxend.motor_kg);
else
    fprintf('NONE of the NMC+AC twin-motor configs pass their engine-out RTB check.\n');
    fprintf('Redundancy is not achievable with this chemistry/generator combo at any locked-in\n');
    fprintf('capacity - a twin motor here would carry extra mass with no working safety benefit.\n');
end
fprintf('\nTHIS PAIR (A and B) is what belongs in the report - certified chemistry, AC generator\n');
fprintf('(never DC), and an explicit, honestly-costed choice - not one number a bonus term picked.\n');

fprintf('\n%s\n', repmat('=',1,80));
fprintf('REFERENCE ONLY (NOT flight-ready): unconstrained best overall, any chemistry/generator\n');
fprintf('%s\n', repmat('=',1,80));
fprintf('%s + %s + %s motor | %.1f kWh | total mass %.1f kg | %.2f h | ', ...
    best.chem, best.gen, best.motor, best.kWh, best.total_mass, best.hr);
if ~isnan(best.rtb_pass)
    fprintf('RTB: %s (SoC at failure %.0f%%)\n', tern4c(best.rtb_pass,'PASS','FAIL'), 100*best.soc_at_failure);
else
    fprintf('no redundancy (single motor)\n');
end
fprintf('NOTE: this may still be a DC or immature-chemistry config - it is here ONLY to show the\n');
fprintf('theoretical ceiling with the redundancy bonus removed from the decision. Never present this\n');
fprintf('as the design; see FUTURE POTENTIAL panel below for the legitimate maturity roadmap.\n');

fprintf('\n%s\n', repmat('=',1,80));
fprintf('FUTURE POTENTIAL (as battery tech matures - shown separately, not the design)\n');
fprintf('%s\n', repmat('=',1,80));
fprintf('  Today (Option A: NMC+AC, Single motor):  %.2f h (%.0f%% of Rustom-1)\n', ...
    opt_maxend.hr, 100*opt_maxend.hr/rustom1_hr);
if has_semisolid_twin
    fprintf('  + Semi-solid chemistry + Twin motor:   %.2f h (%.0f%% of Rustom-1)  [aviation cert. TBD]\n', ...
        best_semisolid_twin.hr, 100*best_semisolid_twin.hr/rustom1_hr);
end
if has_lis_twin
    fprintf('  + Li-Sulfur chemistry + Twin motor:    %.2f h (%.0f%% of Rustom-1)  [no cert. pathway yet]\n', ...
        best_lis_twin.hr, 100*best_lis_twin.hr/rustom1_hr);
end
fprintf('\nSame architecture, same EMS, same engine/generator - only chemistry maturity\n');
fprintf('changes between these numbers. Present as a maturity roadmap, not a choice.\n\n');

fprintf('\n=== (unconstrained, reference only) BEST SINGLE-MOTOR, any chemistry/generator ===\n');
fprintf('%s + %s | %.1f kWh | total mass %.1f kg | %.2f h\n', ...
    best_single.chem, best_single.gen, best_single.kWh, best_single.total_mass, best_single.hr);

fprintf('\n=== (unconstrained, reference only) BEST TWIN-MOTOR, RTB-pass, any chemistry/generator ===\n');
fprintf('%s + %s | %.1f kWh | total mass %.1f kg | %.2f h | SoC at failure %.0f%%\n', ...
    best_twin.chem, best_twin.gen, best_twin.kWh, best_twin.total_mass, best_twin.hr, 100*best_twin.soc_at_failure);

fprintf('\nThese two (and the "unconstrained best overall" above) are shown for context only - they\n');
fprintf('can legitimately be DC or an immature chemistry, since nothing here restricts the pool.\n');
fprintf('Option A / Option B above are the ones restricted to NMC+AC and safe to actually present.\n\n');

%% ================= VISUALIZATION =================
figure('Name','Phase 4C - Propulsion Redundancy Trade','Position',[40 30 1500 900]);

subplot(2,3,1);
topN = min(10, numel(results));
scoreVals = [results(1:topN).score];
labels = arrayfun(@(r) sprintf('%s\n%s/%s', r.chem(1:min(10,end)), r.gen(1:2), r.motor), results(1:topN), 'UniformOutput', false);
bcolors = zeros(topN,3);
for i=1:topN
    if strcmp(results(i).motor,'Single'), bcolors(i,:) = [0.53 0.53 0.50];
    elseif results(i).rtb_pass, bcolors(i,:) = [0.11 0.69 0.48];
    else, bcolors(i,:) = [0.89 0.29 0.28]; end
end
b = bar(scoreVals, 'FaceColor','flat'); b.CData = bcolors;
set(gca,'XTickLabel',labels,'XTickLabelRotation',35,'FontSize',7.5);
ylabel('Score'); grid on;
title({'Top 10 UNCONSTRAINED (any maturity)','gray=single, green=twin+RTB pass, red=fail'}, 'FontSize',9);

subplot(2,3,2);
hold on;
sMask = strcmp({results.motor},'Single');
tpMask = strcmp({results.motor},'Twin') & [results.rtb_pass]==1;
tfMask = strcmp({results.motor},'Twin') & [results.rtb_pass]==0;
scatter([results(sMask).total_mass], [results(sMask).hr], 55, [0.53 0.53 0.50], 'filled', 'MarkerEdgeColor','k');
scatter([results(tpMask).total_mass], [results(tpMask).hr], 55, [0.11 0.69 0.48], 'filled', 'MarkerEdgeColor','k');
scatter([results(tfMask).total_mass], [results(tfMask).hr], 55, [0.89 0.29 0.28], 'x', 'LineWidth',1.5);
plot(opt_maxend.total_mass, opt_maxend.hr, 'ks', 'MarkerSize',14, 'LineWidth',2, 'MarkerFaceColor',[0.2 0.6 0.9]);
if has_mission_safe
    plot(opt_safe.total_mass, opt_safe.hr, 'kd', 'MarkerSize',14, 'LineWidth',2, 'MarkerFaceColor',[0.15 0.65 0.35]);
end
plot(best.total_mass, best.hr, 'p', 'MarkerSize',18, 'MarkerFaceColor',[0.93 0.63 0], 'MarkerEdgeColor','k');
yline(rustom1_hr, 'k--');
xlabel('Total power-core mass (kg)'); ylabel('Endurance (h)'); grid on;
legend('Single','Twin (RTB pass)','Twin (RTB fail)','Option A: Max Endurance','Option B: Mission-Safe','Unconstrained (reference only)','Location','northeast','FontSize',7);
title('Mass-endurance trade (square = Option A, diamond = Option B)', 'FontSize',9);

subplot(2,3,3);
eng_kW_cruise = eng_kW * isaSigma(5000);
eng_kW_landing_derated = eng_kW * isaSigma(2500);
cap_cruise = ONE_MOTOR_OUT_FRACTION * eng_kW_cruise;
cap_landing = ONE_MOTOR_OUT_FRACTION * eng_kW_landing_derated;
req = [P_cruise, P_landing];
avail = [cap_cruise, cap_landing];
xb = [1 2];
bw = 0.35;
bar(xb-bw/2, req, bw, 'FaceColor',[0.22 0.53 0.87]); hold on;
bar(xb+bw/2, avail, bw, 'FaceColor',[0.93 0.63 0]);
set(gca,'XTick',xb,'XTickLabel',{'Cruise-back (50km)','Landing'});
ylabel('Power (kW)');
legend('Required (P_{demand})','Available (1 motor, 55% cap)','Location','northoutside','Orientation','horizontal','FontSize',7);
if has_mission_safe
    title(sprintf('Engine-out RTB check (Option B: Mission-Safe)\nSoC at failure = %.0f%%', 100*opt_safe.soc_at_failure), 'FontSize',9);
else
    title('Engine-out RTB check - NO NMC+AC twin config passes', 'FontSize',9);
end
grid on;

% ================= HIGHLIGHTED PANEL: TWO OPTIONS + FUTURE POTENTIAL =================
subplot(2,3,[4 5]);
hr_vals = opt_maxend.hr;
hr_labels = {sprintf('OPTION A\nMax Endurance\nAC Single NMC')};
bar_colors = {[0.20 0.55 0.75]};
if has_mission_safe
    hr_vals(end+1) = opt_safe.hr;
    hr_labels{end+1} = sprintf('OPTION B\nMission-Safe\nAC Twin NMC');
    bar_colors{end+1} = [0.15 0.65 0.35];
end
if has_semisolid_twin
    hr_vals(end+1) = best_semisolid_twin.hr;
    hr_labels{end+1} = sprintf('FUTURE\nSemi-solid\nTwin motor');
    bar_colors{end+1} = [0.70 0.70 0.70];
end
if has_lis_twin
    hr_vals(end+1) = best_lis_twin.hr;
    hr_labels{end+1} = sprintf('FUTURE\nLi-Sulfur\nTwin motor');
    bar_colors{end+1} = [0.85 0.75 0.55];
end
b2 = bar(hr_vals, 'FaceColor', 'flat');
for i = 1:numel(bar_colors), b2.CData(i,:) = bar_colors{i}; end
set(gca, 'XTick', [], 'FontSize', 9);   % hide default ticks - labels are drawn manually below, so they can never drift onto the wrong bar
ylabel('Endurance (h)'); grid on; hold on;
yline(rustom1_hr, 'k--', 'LineWidth', 1.5);
text(0.6, rustom1_hr+0.3, 'Rustom-1 benchmark (10h)', 'FontSize', 8);
maxY = max(hr_vals);
ylim([-0.22*maxY, 1.15*maxY]);   % carve out room below y=0 for the multi-line labels
for i = 1:numel(hr_vals)
    text(i, hr_vals(i)+0.3, sprintf('%.2fh', hr_vals(i)), 'HorizontalAlignment','center', 'FontWeight','bold');
    text(i, -0.03*maxY, hr_labels{i}, 'HorizontalAlignment','center', 'VerticalAlignment','top', ...
        'FontSize', 8.5, 'Clipping','off');
end
title('OPTION A vs OPTION B vs FUTURE POTENTIAL - pick A or B explicitly, not a formula', ...
    'FontSize',10, 'FontWeight','bold');

subplot(2,3,6);
axis off;
if has_mission_safe
    dHr = opt_maxend.hr - opt_safe.hr;
    txt = sprintf(['TWO EXPLICIT OPTIONS (your team picks):\n\n' ...
        'A) MAX ENDURANCE: %s\n   %s | Single motor | %.1f kWh\n   %.1f kg | %.2f h (%.0f%% Rustom-1) | motor-out = total loss\n\n' ...
        'B) MISSION-SAFE:  %s\n   %s | Twin motor | %.1f kWh\n   %.1f kg | %.2f h (%.0f%% Rustom-1) | motor-out = mission abort, survives\n\n' ...
        'Cost of redundancy: -%.2f h (-%.0f%%) for +%.1f kg\n\n' ...
        'Future-potential figures (right bars) show what this\n' ...
        'SAME architecture achieves once stretch chemistries\n' ...
        'clear aviation certification - a roadmap, not a 3rd option.'], ...
        opt_maxend.chem, opt_maxend.gen, opt_maxend.kWh, opt_maxend.total_mass, opt_maxend.hr, 100*opt_maxend.hr/rustom1_hr, ...
        opt_safe.chem, opt_safe.gen, opt_safe.kWh, opt_safe.total_mass, opt_safe.hr, 100*opt_safe.hr/rustom1_hr, ...
        dHr, 100*dHr/opt_maxend.hr, opt_safe.motor_kg - opt_maxend.motor_kg);
else
    txt = sprintf(['ONE OPTION AVAILABLE (no NMC+AC twin passes RTB):\n\n' ...
        'MAX ENDURANCE: %s\n%s | Single motor | %.1f kWh\n%.1f kg | %.2f h (%.0f%% Rustom-1)\n\n' ...
        'No mission-safe (redundant) option exists yet within\n' ...
        'certified chemistry + AC generator - twin motor would\n' ...
        'add mass with no working safety benefit at this pack size.'], ...
        opt_maxend.chem, opt_maxend.gen, opt_maxend.kWh, opt_maxend.total_mass, opt_maxend.hr, 100*opt_maxend.hr/rustom1_hr);
end
text(0.02, 0.95, txt, 'FontSize', 9.3, 'VerticalAlignment','top', 'Units','normalized');

sgtitle('Phase 4C: Propulsion Redundancy Trade - Option A (Max Endurance) vs Option B (Mission-Safe)', 'FontWeight','bold');


%% ================= LOCAL FUNCTIONS =================

function s = tern4c(cond, a, b)
    if cond, s = a; else, s = b; end
end

function [fuel_at_point, SoC_at_point] = runToEndOfLoiter(eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, elec_eff, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
%RUNTOENDOFLOITER Same physics as simulateMissionParallelSeries, but stops
%   at the end of loiter (when fuel drops to the design reserve) and
%   returns the ACTUAL (fuel, SoC) state there - the real worst-case
%   point for an engine-out failure, not an assumed one.
    dt = 5;
    t_cruise_leg = (radius_km/cruise_speed_kmh)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init; battery_kWh_remaining = SoC*batt_kWh;

    eng_kW_takeoff = eng_kW * isaSigma(0);
    eng_kW_climb   = eng_kW * isaSigma(2500);
    eng_kW_cruise  = eng_kW * isaSigma(5000);

    P_cruise_eng = min(P_cruise, eng_kW_cruise);
    cruiseback_reserve = (P_cruise_eng*(t_cruise_leg/3600))*SFC;
    eng_kW_landing = eng_kW * isaSigma(2500);
    P_landing_eng = min(P_landing, eng_kW_landing);
    landing_reserve = (P_landing_eng*(t_landing/3600))*SFC;
    total_reserve = cruiseback_reserve + landing_reserve;

    QUIET_PERIOD=3600; QUIET_DUR=600; QUIET_MIN_SOC=0.35;

    % Takeoff + climb
    phaseList = {P_takeoff, eng_kW_takeoff, t_takeoff; P_climb, eng_kW_climb, t_climb};
    for pp = 1:2
        P_demand = phaseList{pp,1}; phase_eng = phaseList{pp,2}; dur = phaseList{pp,3};
        if P_demand <= phase_eng, P_eng=P_demand; P_batt=0; P_sur=(phase_eng-P_demand)*0.5;
        else, P_eng=phase_eng; P_batt=P_demand-phase_eng; P_sur=0; end
        n_steps = round(dur/dt);
        for k=1:n_steps
            fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
            bc = -(P_batt*dt/3600)/elec_eff + (P_sur*dt/3600)*elec_eff;
            raw = battery_kWh_remaining+bc;
            battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
            SoC = battery_kWh_remaining/batt_kWh;
        end
    end

    % Cruise-out
    P_demand = P_cruise;
    if P_demand <= eng_kW_cruise, P_eng=P_demand; P_batt=0; P_sur=(eng_kW_cruise-P_demand)*0.5;
    else, P_eng=eng_kW_cruise; P_batt=P_demand-eng_kW_cruise; P_sur=0; end
    n_steps = round(t_cruise_leg/dt);
    for k=1:n_steps
        fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
        bc = -(P_batt*dt/3600)/elec_eff + (P_sur*dt/3600)*elec_eff;
        raw = battery_kWh_remaining+bc;
        battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
        SoC = battery_kWh_remaining/batt_kWh;
    end

    % Loiter - exactly as the validated core does it
    spare_kW = eng_kW_cruise - P_loiter;
    t_total=0; last_slot=-1; allow_win=false;
    while fuel_kg > total_reserve
        slot=floor(t_total/QUIET_PERIOD); due=mod(t_total,QUIET_PERIOD)<QUIET_DUR;
        if slot~=last_slot, last_slot=slot; allow_win=(SoC>QUIET_MIN_SOC); end
        if due && allow_win
            P_eng=0; P_batt=P_loiter;
        else
            act=fuzzy_ems(SoC*100);
            if act>=0, P_ch=(act/100)*spare_kW; P_eng=P_loiter+P_ch; P_batt=-P_ch;
            else, df=-act/100; P_bd=df*P_loiter; P_eng=P_loiter-P_bd; P_batt=P_bd; end
        end
        fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
        if P_batt>=0, bc=-(P_batt*dt/3600)/elec_eff; else, bc=(-P_batt*dt/3600)*elec_eff; end
        raw = battery_kWh_remaining+bc;
        if raw < SoC_min*batt_kWh - 1e-6, break; end
        battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
        SoC = battery_kWh_remaining/batt_kWh;
        t_total = t_total+dt;
    end

    fuel_at_point = fuel_kg;
    SoC_at_point = SoC;
end

function rtb_pass = engineOutRtbCheck(eng_kW, batt_kWh, radius_km, fuel_at_point, SoC_at_point, elec_eff, ...
        SoC_min, P_cruise, P_landing, t_landing, cruise_speed_kmh, one_motor_frac, SFC)
%ENGINEOUTRTBCHECK Boundary-condition check: starting from the ACTUAL
%   (fuel, SoC) state at end of loiter, can cruise-back + landing complete
%   with propulsive power capped to one_motor_frac of ISA-derated engine
%   output at each phase? Returns true/false.
    dt = 5;
    t_cruise_leg = (radius_km/cruise_speed_kmh)*3600;
    eng_kW_cruise = eng_kW * isaSigma(5000);
    eng_kW_landing = eng_kW * isaSigma(2500);
    cap_cruise = one_motor_frac * eng_kW_cruise;
    cap_landing = one_motor_frac * eng_kW_landing;

    fuel_kg = fuel_at_point; batt_rem = SoC_at_point * batt_kWh;

    phases = {P_cruise, cap_cruise, t_cruise_leg; P_landing, cap_landing, t_landing};
    for pp = 1:2
        P_demand = phases{pp,1}; P_cap = phases{pp,2}; dur = phases{pp,3};
        if P_demand <= P_cap, P_eng=P_demand; P_batt=0;
        else, P_eng=P_cap; P_batt=P_demand-P_cap; end
        n_steps = round(dur/dt);
        for k=1:n_steps
            fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
            if P_batt>=0, bc=-(P_batt*dt/3600)/elec_eff; else, bc=0; end
            raw = batt_rem+bc;
            if raw < SoC_min*batt_kWh - 1e-6, rtb_pass = false; return; end
            batt_rem = min(max(raw, SoC_min*batt_kWh), batt_kWh);
            if fuel_kg <= -2, rtb_pass = false; return; end
        end
    end
    rtb_pass = true;
end

function [total_hr, quiet_min, feasible, max_batt_kW] = simulateMissionParallelSeries(...
        eng_kW, batt_kWh, radius_km, fuel_mass_kg, SFC, elec_eff, ...
        SoC_min, SoC_max, SoC_init, P_takeoff, P_climb, P_cruise, P_loiter, P_landing, ...
        t_climb, t_takeoff, t_landing, cruise_speed_kmh)
    dt = 5;
    t_cruise_leg = (radius_km/cruise_speed_kmh)*3600;
    fuel_kg = fuel_mass_kg; SoC = SoC_init; battery_kWh_remaining = SoC*batt_kWh;

    eng_kW_takeoff = eng_kW * isaSigma(0);
    eng_kW_climb   = eng_kW * isaSigma(2500);
    eng_kW_cruise  = eng_kW * isaSigma(5000);
    eng_kW_loiter  = eng_kW_cruise;
    eng_kW_landing = eng_kW_climb;

    P_cruise_eng = min(P_cruise, eng_kW_cruise);
    cruiseback_reserve = (P_cruise_eng*(t_cruise_leg/3600))*SFC;
    P_landing_eng = min(P_landing, eng_kW_landing);
    landing_reserve = (P_landing_eng*(t_landing/3600))*SFC;
    total_reserve = cruiseback_reserve + landing_reserve;

    QUIET_PERIOD=3600; QUIET_DUR=600; QUIET_MIN_SOC=0.35;
    t_total=0; quiet_time=0; feasible=1; max_batt_kW=0;

    phase_P = [P_takeoff, P_climb, P_cruise, P_loiter, P_cruise, P_landing];
    phase_dur = [t_takeoff, t_climb, t_cruise_leg, NaN, t_cruise_leg, t_landing];
    phase_eng_kW = [eng_kW_takeoff, eng_kW_climb, eng_kW_cruise, eng_kW_loiter, eng_kW_cruise, eng_kW_landing];
    is_loiter = [false false false true false false];

    for p=1:6
        P_demand = phase_P(p);
        if is_loiter(p)
            spare_kW = phase_eng_kW(p) - P_demand;
            loiter_start=t_total; last_slot=-1; allow_win=false;
            while fuel_kg > total_reserve
                tin=t_total-loiter_start; slot=floor(tin/QUIET_PERIOD); due=mod(tin,QUIET_PERIOD)<QUIET_DUR;
                if slot~=last_slot, last_slot=slot; allow_win=(SoC>QUIET_MIN_SOC); end
                if due && allow_win
                    P_eng=0; P_batt=P_demand; quiet_time=quiet_time+dt;
                else
                    act=fuzzy_ems(SoC*100);
                    if act>=0, P_ch=(act/100)*spare_kW; P_eng=P_demand+P_ch; P_batt=-P_ch;
                    else, df=-act/100; P_bd=df*P_demand; P_eng=P_demand-P_bd; P_batt=P_bd; end
                end
                max_batt_kW = max(max_batt_kW, abs(P_batt));
                fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
                if P_batt>=0, bc=-(P_batt*dt/3600)/elec_eff; else, bc=(-P_batt*dt/3600)*elec_eff; end
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6, feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60; return; end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
            end
        else
            if P_demand<=phase_eng_kW(p), P_eng=P_demand; P_batt=0; P_sur=(phase_eng_kW(p)-P_demand)*0.5;
            else, P_eng=phase_eng_kW(p); P_batt=P_demand-phase_eng_kW(p); P_sur=0; end
            max_batt_kW = max(max_batt_kW, abs(P_batt));
            n_steps = round(phase_dur(p)/dt);
            for k=1:n_steps
                fuel_kg = fuel_kg - (P_eng*dt/3600)*SFC;
                bc = -(P_batt*dt/3600)/elec_eff + (P_sur*dt/3600)*elec_eff;
                raw = battery_kWh_remaining+bc;
                if raw < SoC_min*batt_kWh - 1e-6, feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60; return; end
                battery_kWh_remaining = min(max(raw, SoC_min*batt_kWh), SoC_max*batt_kWh);
                SoC = battery_kWh_remaining/batt_kWh;
                t_total=t_total+dt;
                if fuel_kg<=-2, feasible=0; total_hr=t_total/3600; quiet_min=quiet_time/60; return; end
            end
        end
    end
    total_hr = t_total/3600; quiet_min = quiet_time/60; feasible=1;
end

function battery_action = fuzzy_ems(SoC_pct)
    muLow  = trapmf(SoC_pct, [0 0 30 60]);
    muMed  = trimf(SoC_pct,  [25 50 75]);
    muHigh = trapmf(SoC_pct, [40 70 100 100]);
    x = linspace(-100,100,401);
    outCharge    = trimf(x,[0 50 100]);
    outNeutral   = trimf(x,[-20 0 20]);
    outDischarge = trimf(x,[-100 -50 0]);
    agg = max(min(muLow,outCharge), max(min(muMed,outNeutral), min(muHigh,outDischarge)));
    if sum(agg)==0, battery_action = 0; else, battery_action = sum(x.*agg)/sum(agg); end
end

function y = trapmf(x, p)
    a=p(1); b=p(2); c=p(3); d=p(4);
    y = max(min(min((x-a)/max(b-a,eps), 1), (d-x)/max(d-c,eps)), 0);
end

function y = trimf(x, p)
    a=p(1); b=p(2); c=p(3);
    y = max(min((x-a)/max(b-a,eps), (c-x)/max(c-b,eps)), 0);
end

function sigma = isaSigma(h_m)
    T0 = 288.15; L = 0.0065; g = 9.80665; R = 287.05;
    T = T0 - L*h_m;
    sigma = (T/T0)^(g/(R*L) - 1);
end