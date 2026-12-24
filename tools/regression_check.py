#!/usr/bin/env python3
"""Bounded adversarial regression suite on explicitly disposable databases (stdlib only).
Examples: python tools/regression_check.py sqlite --db /tmp/ledger_regression.sqlite --extended
          python tools/regression_check.py postgres --db booking_ledger_regression
Never point it at existing data: each case recreates its named database.
The --baseline-sql audit option replays the fixtures on an old source directory.
"""
import argparse, datetime as dt, json, os, random, sys
from pathlib import Path
import run_tests as rt
import compare_engines as ce
from decimal import Decimal
def line(t,b,k,d,lines):
    return f"INSERT INTO ledger_txn VALUES({t},{b},'regress-{t}','{k}','{d}','EUR'); INSERT INTO ledger_entry VALUES "+','.join(f'({t},{i+1},{a},{v})' for i,(a,v) in enumerate(lines))+';'
def pay(t,b,parent,token,gross,cap):
    return f"INSERT INTO payment VALUES({t},{b},{parent},'{token}','regress-{t}',{gross},{cap});"
def fee(x,bps):return (x*bps+5000)//10000
def refund(t,d,gross=11200,fees=1500,host=9700):
    return line(t,6,'refund',d,[(1,-gross),(2,fees),(4,host)])+pay(t,6,19,'tok_synthetic_0026',gross,22400)
def recover(t,d,amt=9700):
    return line(t,6,'recovery',d,[(1,amt),(4,-amt)])
def payout_booking4(a):
    return line(9203,4,'payout','2026-04-07 16:00:00',[(a,19400),(1,-19400)])+"INSERT INTO payout VALUES(9203,4,'regress-bank',19400); UPDATE booking SET arrival_at='2026-04-06 14:00:00' WHERE booking_id=4;"
def tie(after,wrong=False):
    paid=23764 if wrong else 11882
    return "UPDATE booking SET arrival_at='2026-04-12 10:00:00' WHERE booking_id=25;"+line(9910,25,'refund','2026-04-13 12:00:00',[(1,-13720),(2,1470),(2,368),(43,11882)])+"INSERT INTO payment SELECT 9910,25,76,card_token,'regress-tie-refund',13720,27440 FROM payment WHERE txn_id=76;"+line(9911,25,'payout','2026-04-13 12:00:01' if after else '2026-04-13 12:00:00',[(43,paid),(1,-paid)])+f"INSERT INTO payout VALUES(9911,25,'regress-tie-payout',{paid});"
def stay(n,mixed=False,monthly=False):
    # Listing3 has seven Weekly offers March21-27, no active claims. Add the
    # eighth offer or Monthly offer only in scratch; keep price agreed exactly.
    start=dt.date(2026,3,21);end=start+dt.timedelta(days=n);sql=""
    if n==8 and not mixed:sql+="INSERT INTO nightly_offer VALUES(3,'2026-03-28',2,10575,NULL);"
    if monthly:sql+="INSERT INTO nightly_offer VALUES(3,'2026-03-21',3,10000,NULL);"
    sql+=f"INSERT INTO booking VALUES(9900,3,26,21,'2026-03-15 10:00:00','{start}','{end}',2,'confirmed',NULL,NULL);"
    amounts=[]
    for i in range(n):
        d=start+dt.timedelta(days=i)
        plan=3 if monthly else (1 if mixed and i>0 else 2)
        price=10000 if monthly else (11750 if plan==1 else 10575)
        amounts.append(price)
        sql+=f"INSERT INTO booked_night VALUES(9900,'{d}',3,{plan},{price}); INSERT INTO night_claim VALUES(3,'{d}',9900);"
    room=sum(amounts);g=sum(fee(x,1200) for x in amounts);h=sum(fee(x,300) for x in amounts)
    return sql+line(9901,9900,'charge','2026-03-15 10:00:01',[(1,room+g),(7,-room),(2,-g)])+pay(9901,9900,'NULL','tok_synthetic_0026',room+g,'NULL')+line(9902,9900,'host_fee','2026-03-15 10:00:02',[(7,h),(2,-h)])
def data(eng,folder,extras,kind):
    eng.recreate();family='mysql' if kind in ('mysql','mariadb') else kind
    files=['schema.sql']+(['optional/'+family+'_extras.sql'] if extras else [])+['seed.sql','views.sql']
    # One direct, fail-fast SQL feed to a fresh scratch database.
    ok,_,err=eng.script(chr(10).join((folder/f).read_text(encoding='utf8') for f in files))
    if not ok:raise RuntimeError('load fixture: '+err)
def result(eng,folder,kind):
    files=('tests.sql','tests_time_sqlite.sql' if kind=='sqlite' else 'tests_time_standard.sql')
    ok,out,err=eng.script(chr(10).join((folder/f).read_text(encoding='utf8') for f in files),tabular=True)
    if not ok:raise RuntimeError('suite: '+err)
    rows=rt.parse_results(out)
    return {'count':len(rows),'failed':[x[0] for x in rows if x[-1]!='PASS']}
def apply(eng,sql):
    ok,_,err=eng.script('BEGIN;\n'+sql.replace(';',';\n')+'\nCOMMIT;\n')
    return ok,err
def refund_rounding_cases(eng,folder,kind,old):
    # Frozen R4.2 fixtures: actual settled cents and expected failure ID.
    events={
      'bad_zero_fee':[(11200,[0])], 'bad_all_fee':[(11200,[3000])],
      'good_partial_112':[(11200,[1200,300])], 'good_two_56':[(5600,[600,150]),(5600,[600,150])],
      'good_full':[(22400,[2400,600])], 'good_odd_cent':[(10001+fee(10001,1200),[fee(10001,1200),fee(10001,300)])],
      'good_one_cent':[(1,[0,0])],
      'good_final_residual':[(11256,[1206,302]),(11144,[1194,298])],
      'bad_final_residual':[(11256,[1206,302]),(11144,[1194,299])],
      'bad_unrepresentable_gross':[(5,[0,0])],
      'bad_cumulative_room_and_host':[(x+fee(x,1200),[fee(x,1200),fee(x,300)]) for x in (1729,15412,1387,1054,419)],
      'bad_exhausted_room_nonfinal':[(x+fee(x,1200),[fee(x,1200),fee(x,300)]) for x in (4,4,19992)],
      'bad_cumulative_guest_only':[(x+fee(x,1200),[fee(x,1200),fee(x,300)]) for x in (12213,6197,1588)],
      'bad_cumulative_host_only':[(x+fee(x,1200),[fee(x,1200),fee(x,300)]) for x in (14523,1086,4390)],
      'good_fee_caps_exact_before_final':[(22399,[2400,600]),(1,[0,0])],
      'bad_N1_uncapped':[(7448,[798,200]),(7448,[798,200]),(7493,[803,201])],
      'good_N1_capped':[(7448,[798,200]),(7448,[798,200]),(7493,[803,200])],
      'good_N1_capped_final':[(7448,[798,200]),(7448,[798,200]),(7493,[803,200]),(11,[1,0])],
      'good_guest_cap':[(13679,[1466,366]),(6941,[744,186]),(1778,[190,48])],
      'good_guest_cap_then_partial_final':[(13679,[1466,366]),(6941,[744,186]),(1778,[190,48]),(1,[0,0]),(1,[0,0])],
      'bad_guest_cap_wrong_combined':[(13679,[1466,366]),(6941,[744,186]),(1778,[191,48])],
      'good_host_cap_then_final':[(16266,[1743,436]),(1216,[130,33]),(4917,[527,131]),(1,[0,0])],
      'bad_N1_undercapped':[(7448,[798,200]),(7448,[798,200]),(7493,[803,199])],
    }
    out={};data(eng,folder,False,kind)
    for name,seq in events.items():
        sql=''
        for i,(gross,fees) in enumerate(seq):
            t=9801+i;host=gross-sum(fees)
            ls=[(1,-gross)]+[(2,v) for v in fees if v]+([(4,host)] if host else [])
            sql+=line(t,6,'refund',f'2026-03-12 10:0{i}:00',ls)+pay(t,6,19,'tok_synthetic_0026',gross,22400)
        ok,err=apply(eng,sql);checks=result(eng,folder,kind) if ok else None
        row=eng.rows('SELECT guest_refunded_cents,host_receivable_open_cents,fee_revenue_cents FROM v_booking_settlement WHERE booking_id=6;')
        expected=[sum(x[0] for x in seq),sum(x[0]-sum(x[1]) for x in seq),3000-sum(sum(x[1]) for x in seq)]
        fail='T79' if name=='bad_final_residual' else 'T83' if name.startswith('bad_') else None
        matched=ok and checks['count']==(107 if old else 111) and [Decimal(x) for x in row[0]]==expected and (fail in checks['failed'] if fail else not checks['failed'])
        # Core-only scratch fixture: remove only new test events, never old rows.
        clean,err2=apply(eng,'DELETE FROM payment WHERE txn_id BETWEEN 9801 AND 9809; DELETE FROM ledger_entry WHERE txn_id BETWEEN 9801 AND 9809; DELETE FROM ledger_txn WHERE txn_id BETWEEN 9801 AND 9809;')
        restored=eng.rows('SELECT guest_refunded_cents,host_receivable_open_cents,fee_revenue_cents FROM v_booking_settlement WHERE booking_id=6;')
        matched=matched and clean and [Decimal(x) for x in restored[0]]==[0,0,3000]
        out[name]={'matched':matched,'checks':checks,'actual_balance':row[0],'expected_balance':expected}
        print('rounding',name,matched,flush=True)
    return {'matched':all(x['matched'] for x in out.values()),'count':len(out),'cases':out}

def transport_case(eng,folder,kind):
    data(eng,folder,True,kind)
    def change(sql):
        ok,_,err=eng.script(sql)
        if not ok: raise RuntimeError(err)
    change("UPDATE app_user SET email='a@b.c|d',display_name='e' WHERE user_id=1;")
    a=rt.fingerprint(eng,['app_user']);change("UPDATE app_user SET email='a@b.c',display_name='d|e' WHERE user_id=1;")
    b=rt.fingerprint(eng,['app_user'])
    change("UPDATE host_profile SET bio=NULL WHERE user_id=1;");c=rt.fingerprint(eng,['host_profile'])
    change("UPDATE host_profile SET bio='' WHERE user_id=1;");d=rt.fingerprint(eng,['host_profile'])
    # Generate exact bytes in the database itself, rather than send a literal
    # source newline through a platform text-mode CLI (Windows may use CRLF).
    def expr(values):
        if kind=='postgres': return '||'.join('chr('+str(x)+')' for x in values)
        return 'char('+','.join(map(str,values))+')'
    def view_name():
        return [x for x in eng.structured_rows('v_host_income','host_id') if str(x[0])=='1'][0][1]
    change("UPDATE app_user SET display_name="+expr([65,9,66,10,67])+" WHERE user_id=1;");lf=view_name()
    change("UPDATE app_user SET display_name="+expr([65,9,66,13,10,67])+" WHERE user_id=1;");crlf=view_name()
    change("UPDATE app_user SET display_name='001' WHERE user_id=1;");one=view_name()
    change("UPDATE app_user SET display_name='1' WHERE user_id=1;");two=view_name()
    matched=a!=b and c!=d and lf=='A\tB\nC' and crlf=='A\tB\r\nC' and ce.norm(one,False)!=ce.norm(two,False) and ce.norm('1.00',True)==ce.norm('1',True) and ce.norm(None,False)!=ce.norm('NULL',False)
    return {'matched':matched,'fingerprints':[a,b,c,d],'actual_view_text':[lf,crlf,one,two]}

def run_cases(eng,folder,kind,old,extended):
    cases=[
      ('wrong_fee_payout',True,payout_booking4(2),'T84'),('wrong_receivable_payout',True,payout_booking4(4),'T84'),('correct_payout',True,payout_booking4(3),None),
      ('append_payout',True,'INSERT INTO ledger_entry VALUES(21,3,2,100),(21,4,3,-100);','T84'),
      ('append_payout_other',True,'INSERT INTO ledger_entry VALUES(24,3,8,1000),(24,4,2,-1000);','T84'),
      ('premature_recovery',True,recover(9901,'2026-03-12 10:00:00')+refund(9902,'2026-03-13 10:00:00'),'T85'),
      ('proper_recovery',True,refund(9901,'2026-03-12 10:00:00')+recover(9902,'2026-03-13 10:00:00'),None),
      ('hidden_over_recovery',True,refund(9901,'2026-03-12 10:00:00',5600,750,4850)+recover(9902,'2026-03-13 10:00:00')+refund(9903,'2026-03-14 10:00:00',5600,750,4850),'T85'),
      ('same_second',True,tie(False),None),('next_second',True,tie(True),None),
      ('same_second_wrong_payout',True,tie(False,True),'T34'),
      ('weekly_6',True,stay(6),'T86'),('weekly_7',True,stay(7),None),('weekly_8',True,stay(8),None),
      ('mixed_7_weekly',True,stay(7,mixed=True),None),('monthly_1',True,stay(1,monthly=True),'T86'),
      ('weekly_mutation',True,"UPDATE booked_night SET plan_id=2 WHERE booking_id=1 AND stay_date='2026-03-17';",'T86'),
      ('booked_after_charge',True,"UPDATE booking SET booked_at='2026-03-30 10:00:00' WHERE booking_id=7;",'T87'),
      ('arrival_before_booked',True,"UPDATE booking SET arrival_at='2025-01-01 10:00:00' WHERE booking_id=7;",'T87'),
      # Inventory dates are not local check-out timestamps. Test the defined
      # chronology, not an invented upper limit or property time-zone rule.
      ('late_night_within_stay',True,"UPDATE booking SET arrival_at='2026-04-07 23:59:59' WHERE booking_id=4;",None),
      ('departure_before_arrival',True,"UPDATE booking SET arrival_at='2026-04-07 23:59:59',departure_at='2026-04-07 23:59:58' WHERE booking_id=4;",'REJECT'),
      ('refund_before_charge',True,line(9801,6,'refund','2026-02-10 08:00:00',[(1,-11200),(2,1500),(3,9700)])+pay(9801,6,19,'tok_synthetic_0026',11200,22400),'T87'),
      ('cycle_region_city',True,"UPDATE location SET parent_id=3 WHERE location_id=2;",'T09'),
      ('cycle_two_regions',True,"UPDATE location SET parent_id=5 WHERE location_id=2; UPDATE location SET parent_id=2 WHERE location_id=5;",'T09'),
      ('revision_update',True,"UPDATE fee_schedule SET guest_bps=1300 WHERE schedule_id=21;",'REJECT'),
      ('future_revision',True,"INSERT INTO fee_schedule VALUES(999,'2027-01-01',1300,300);",None),
      ('revision_delete_unused',True,"INSERT INTO fee_schedule VALUES(999,'2027-01-01',1300,300); DELETE FROM fee_schedule WHERE schedule_id=999;",'REJECT'),
    ]
    if kind=='sqlite':
        cases += [
          ('fractional_line',True,'INSERT INTO ledger_entry VALUES(24,3,8,0.5),(24,4,2,-0.5);','REJECT'),
          ('text_money',True,"INSERT INTO ledger_entry VALUES(24,3,7,'not-money');",'REJECT'),
          ('overflow_money',True,'INSERT INTO ledger_entry VALUES(24,3,7,2147483648),(24,4,2,-2147483648);','REJECT'),
          ('invalid_arrival',True,"UPDATE booking SET arrival_at='1900-garbage' WHERE booking_id=7;",'T71'),
          ('hour24',False,"UPDATE ledger_txn SET posted_at='2026-03-10 24:00:00' WHERE txn_id=21;",'T71'),
          ('impossible_date',False,"UPDATE ledger_txn SET posted_at='2026-02-30 12:00:00' WHERE txn_id=21;",'T71'),
          ('t_separator_23h',False,"UPDATE ledger_txn SET posted_at='2026-03-10T16:45:00' WHERE txn_id=21;",'T71'),
          ('canonical_24h',False,"UPDATE ledger_txn SET posted_at='2026-03-10 17:45:00' WHERE txn_id=21;",None),
          ('canonical_just_under24h',False,"UPDATE ledger_txn SET posted_at='2026-03-10 17:44:59' WHERE txn_id=21;",'T71'),
          ('noncanonical_calendar',True,"INSERT INTO calendar_day VALUES('2026-4-06',NULL);",'T74'),
          ('alternate_claim_key',True,"INSERT INTO calendar_day VALUES('2026-4-06',NULL); INSERT INTO nightly_offer VALUES(1,'2026-4-06',1,10000,NULL); INSERT INTO booked_night VALUES(4,'2026-4-06',1,1,10000); INSERT INTO night_claim VALUES(1,'2026-4-06',4);",'T74'),
          ('revision_replace_pk',True,"REPLACE INTO fee_schedule VALUES(21,'2027-01-01',1300,300);",'REJECT'),
          ('revision_replace_date',True,"REPLACE INTO fee_schedule SELECT 999,valid_from,1300,300 FROM fee_schedule WHERE schedule_id=1;",'REJECT'),
        ]
    out={}
    for name,extras,sql,expected in cases:
        # Base cycle is explicitly known bounded-interrupt from independent audit;
        # do not execute unbounded recursive query on the old version.
        if old and name.startswith('cycle_'):
            out[name]={'skipped':'old cyclic checker is unbounded; separately reproduced with SQLite progress handler'}
            continue
        data(eng,folder,extras,kind)
        old_facts=eng.structured_rows('mart_fact_night','booking_id, date_key') if name=='future_revision' else None
        old_settlement=eng.structured_rows('v_booking_settlement','booking_id') if name=='future_revision' else None
        ok,err=apply(eng,sql)
        checks=result(eng,folder,kind) if ok else None
        matched=(not ok if expected=='REJECT' else ok and checks['count']==(107 if old else 111) and (expected in checks['failed'] if expected else not checks['failed']))
        out[name]={'committed':ok,'error':err,'checks':checks,'expect':expected,'matched':matched}
        if name=='future_revision':
            unchanged=(old_facts==eng.structured_rows('mart_fact_night','booking_id, date_key') and old_settlement==eng.structured_rows('v_booking_settlement','booking_id'))
            matched=matched and unchanged;out[name]['old_reports_unchanged']=unchanged;out[name]['matched']=matched
        print(name,ok,checks,matched,flush=True)
    # Lossless fingerprints and real view text (candidate tool only).
    if not old:
        out['lossless_transport']=transport_case(eng,folder,kind)
        print('lossless_transport',out['lossless_transport']['matched'],flush=True)
    out["r4_refund_rounding"]=refund_rounding_cases(eng,folder,kind,old)
    if extended:
        if kind!='sqlite':raise ValueError('extended scan is a bounded SQLite-only probe')
        scan=[]
        for t,b,host in [(1,1,1),(2,1,1),(3,1,1),(4,1,1),(5,1,1),(8,2,2),(21,6,1)]:
            accts=[1,2,2*host+1,2*host+2]
            for a in accts:
                for z in accts:
                    if a==z:continue
                    data(eng,folder,True,kind)
                    ok,err=apply(eng,f'INSERT INTO ledger_entry VALUES({t},98,{a},100),({t},99,{z},-100);')
                    checks=result(eng,folder,kind) if ok else None
                    scan.append({'event':t,'accounts':[a,z],'committed':ok,'failed':checks['failed'] if checks else []})
        undetected=[x for x in scan if x['committed'] and not x['failed']]
        out['append_scan']={'matched':not undetected,'count':len(scan),'undetected':undetected,'cases':scan}
        print('append_scan',len(scan),len(undetected),flush=True)
        histories=[];rng=random.Random(6003)
        # 144 independent legal booking6 histories, including deliberately capped
        # near-full sequences, odd rounding, guest/host cap, full and partial.
        special=[[6650,6650,6690,10],[12213,6197,1588,1,1],[14523,1086,4390,1],[10050,9950],[1],[19999,1]]
        for k in range(144):
            if k<len(special):parts=special[k]
            else:
                total=20000 if k%3==0 else rng.randint(1,19999)
                n=min(total,1+k%6)
                cuts=sorted(rng.sample(range(1,total),n-1))
                parts=[b-a for a,b in zip([0]+cuts,cuts+[total])]
            data(eng,folder,True,kind)
            remroom,rg,rh=20000,2400,600;sql='';pending=0
            for i,room in enumerate(parts):
                remroom-=room
                g=rg if remroom==0 else min(rg,fee(room,1200));h=rh if remroom==0 else min(rh,fee(room,300))
                rg-=g;rh-=h;gross=room+g;share=room-h;pending+=share
                t=9800+2*i;d=f'2026-03-{12+i:02d} 10:00:00'
                lines=[(1,-gross)]+([(2,g+h)] if g+h else [])+([(4,share)] if share else [])
                sql+=line(t,6,'refund',d,lines)+pay(t,6,19,'tok_synthetic_0026',gross,22400)
                if pending and (k%2==0 or i==len(parts)-1):
                    sql+=recover(t+1,f'2026-03-{12+i:02d} 10:00:01',pending);pending=0
            ok,err=apply(eng,sql);checks=result(eng,folder,kind) if ok else None
            expected_fee=rg+rh;expected_guest_net=remroom+rg;expected_host=remroom-rh
            row=eng.rows('SELECT guest_net_paid_cents,host_entitlement_cents,fee_revenue_cents,host_receivable_open_cents FROM v_booking_settlement WHERE booking_id=6;')
            matched=ok and not checks['failed'] and [Decimal(x) for x in row[0]]==[expected_guest_net,expected_host,expected_fee,0]
            histories.append({'parts':parts,'failed':checks['failed'] if checks else [err],'matched':matched})
        out['legal_histories']={'matched':all(x['matched'] for x in histories),'count':len(histories),'seed':6003,'cases':histories}
        print('legal_histories',len(histories),sum(x['matched'] for x in histories),flush=True)
    return out
def main():
    a=argparse.ArgumentParser(description=__doc__);a.add_argument('dbms',choices=['sqlite','postgres','mysql','mariadb']);a.add_argument('--db',required=True,help='explicit disposable scratch database only');a.add_argument('--client');a.add_argument('--extended',action='store_true');a.add_argument('--baseline-sql');a.add_argument('--evidence')
    x=a.parse_args();kind=x.dbms
    eng=rt.SqliteEngine(x.db) if kind=='sqlite' else rt.CliEngine(kind,x.client or ('mariadb -u root' if kind=='mariadb' else 'mysql -u root'),x.db)
    folder=Path(x.baseline_sql or rt.SQL);result=run_cases(eng,folder,kind,bool(x.baseline_sql),x.extended)
    if x.evidence:Path(x.evidence).write_text(json.dumps(result,indent=2),encoding='utf8')
    good=all(v.get('matched',True) for v in result.values())
    print('REGRESSION RESULT', 'PASS' if good else 'FAIL (baseline discrepancies or candidate failures)')
    return 0 if good else 1
if __name__=='__main__':sys.exit(main())
