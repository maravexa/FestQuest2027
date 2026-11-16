#!/usr/bin/env python3
"""Compile the sealed S25 development definitions; never invent missing mappings."""
from __future__ import annotations
import argparse, copy, hashlib, json, re, functools
from pathlib import Path
ROOT = Path(__file__).resolve().parents[3]
DATA = ROOT / 'mods/iconic_elements/data/seasons'
CATALOG = 'iconic_s25_development_v1'
KERNEL_FILES = tuple(sorted({
    'mods/iconic_elements/native/generate_s25_native.py',
    'mods/iconic_elements/native/Cargo.toml',
    'mods/iconic_elements/native/Cargo.lock',
    'mods/iconic_elements/native/build.rs',
    'mods/iconic_elements/data/seasons/s25_identity.json',
    'mods/iconic_elements/data/seasons/s25_source_snapshot.json',
    'mods/iconic_elements/third_party/openetg/src/rs/Cargo.toml',
    'mods/iconic_elements/third_party/openetg/src/rs/build.rs',
    'mods/iconic_elements/third_party/openetg/src/cards.csv',
    'mods/iconic_elements/third_party/openetg/src/vanilla/cards.csv',
} | {
    file.relative_to(ROOT).as_posix()
    for folder in ('mods/iconic_elements/native/src', 'mods/iconic_elements/third_party/openetg/src/rs/src')
    for file in (ROOT/folder).rglob('*.rs') if file.name != 'generated.rs'
}))

def kernel_hashes():
    return {path: hashlib.sha256((ROOT/path).read_bytes()).hexdigest() for path in KERNEL_FILES}

def exact(value, keys, label):
    if not isinstance(value, dict) or set(value) != set(keys):
        raise ValueError(f'{label}: unexpected or missing fields')
def integer(value, low, high):
    if type(value) is not int or not low <= value <= high:
        raise ValueError(f'Expected integer {low}..{high}: {value!r}')
    return value
def digest(value):
    if not isinstance(value, str) or re.fullmatch('[0-9a-f]{64}', value) is None:
        raise ValueError('Invalid SHA256')
def quoted(value):
    if not isinstance(value, str) or not value or any(ord(c)<32 for c in value):
        raise ValueError('Expected nonempty printable text')
    return json.dumps(value, ensure_ascii=False)
def read_json(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError('Duplicate JSON field: '+key)
            result[key] = value
        return result
    return json.loads(path.read_text(), object_pairs_hook=unique)

SUPPORTED_CREATURE_KEYWORDS={'MOMENTUM','RECOIL','REPAIR','LAUNCHER','RAISE_DEAD','SOUL_TRAP','DISPEL','PICKPOCKET','CLEANSE','DOUBLE_ABILITY','SP_DRAIN','DISABLE_GEAR','SP_COST_REDUCTION_GEAR','ATTACK_PLUS_HALF_HP','LIFESTEAL','BLOODLUST','HEAL_ON_KILL','TURN_UNDEAD','OVERSHIELD_ON_KILL','OVERSHIELD_ON_DEATH','FERAL_VENGEANCE','HERDSTRIKE','MAX_HEAL','OVERHEAL_PER_TURN','ATTACK_EQUALS_HP','OVERHEAL_PER_UNSPENT_TURN','HEAL_ON_DMG','RECRUIT_SKELETON','RESTLESS_BONES','RECYCLE','SPLASH','ATTACK_PER_MAGE','ATTACK_PER_CASTER','RESIST_ALL','ATTACK_EQUALS_HALF_HP','DOUBLE_HEALING','ANTIDOTE','DIRECT','POISON_BLADES','ROTBORN','UNTARGETABLE','HASTE','STUN_MELEE','PIP_MELEE','REGENERATE','REGENERATE_ADJACENT','MENDING','AUTO_BRACE','BEAST_BANE','','RESIST','RESIST_MELEE','RESIST_RANGED','RESIST_SPELL','RESIST_UNDEAD','RESIST_BEAST','STUN','DODGE','COMPANION','FORMATION','BOUNTY_HUNTER','UNDEAD_BANE','PARRY','VALOR','INSPIRE','RECRUIT_IMPERIAL','UNTARGETABLE_UNTIL_LAST','SWEEP'}
BODY_FIELDS=['attack_type','element','damage_modifier','health_modifier','shield_modifier','speed_modifier','keyword','keyword_value','elemental_chance','elemental_chance_bonus','elemental_resistances','elemental_stack_immunity','stack_count','use_proc_standard','area_radius','fan_width','sweep_distance','sweep_decay','damage_pattern','overheals']
def validate_body(body):
    exact(body,['attack_ability','defense_ability','passive_ability'],'creature profile')
    for ability in body.values():
        if ability is None:continue
        exact(ability,BODY_FIELDS,'creature ability')
        if ability['keyword'] not in SUPPORTED_CREATURE_KEYWORDS:raise ValueError('Creature keyword has no native handler')
        if ability['element'] not in ('PHYSICAL','MAGIC','FIRE','FROST','STORM','POISON','HEX','SHRED','HEAL','SANGUINE','NONE') or ability['attack_type'] not in ('MELEE','RANGED','SPELL'):raise ValueError('Unsupported creature attack profile')
        if ability['health_modifier']!=0 or ability['damage_pattern']!=0:raise ValueError('Unimplemented creature stat/area shape')
        for f in ('damage_modifier','health_modifier','shield_modifier','speed_modifier'):integer(ability[f],-99,99)
        for f in ('keyword_value','elemental_chance','elemental_chance_bonus'):integer(ability[f],-1,300)
        for f in ('stack_count','area_radius','fan_width','sweep_distance','sweep_decay','damage_pattern'):integer(ability[f],0,20)
        for f in ('elemental_stack_immunity','use_proc_standard','overheals'):
            if type(ability[f]) is not bool:raise ValueError('Invalid creature flag')
        if not isinstance(ability['elemental_resistances'],list) or any(x not in ('PHYSICAL','MAGIC','FIRE','FROST','STORM','POISON','HEX','SHRED','HEAL','SANGUINE','NONE') for x in ability['elemental_resistances']):raise ValueError('Unsupported creature resist profile')
def refined_body(row):
    body=copy.deepcopy(row['body'])
    attack=body['attack_ability'] or body['defense_ability']
    passive=body['passive_ability']
    # Recruitment, recycling and healing are the identifying mechanic on these bodies.
    special={'sl_bonehunter_squatch':'RECRUIT_SKELETON','il_empress_rachel':'RECRUIT_IMPERIAL'}
    if row['id'] in special:
        passive=next(copy.deepcopy(a) for a in body.values() if a and a['keyword']==special[row['id']])
    elif any(a and a['keyword']=='PICKPOCKET' for a in body.values()):
        passive=next(copy.deepcopy(a) for a in body.values() if a and a['keyword']=='PICKPOCKET')
    elif row['id'].startswith('tf_recycler_'):
        passive=next(copy.deepcopy(a) for a in body.values() if a and a['keyword']=='RECYCLE')
    elif row['id'].startswith('gg_') and body['defense_ability'] and body['defense_ability']['element']=='HEAL':
        attack=copy.deepcopy(body['defense_ability']);attack['damage_modifier']=max(1,attack['shield_modifier']);attack['shield_modifier']=0
    if row['id'] in ('mg_conjurer_michael','sl_mushroom_spirit_taylor'):
        attack['keyword']='RAISE_DEAD';passive=None
    if row['id']=='il_imperial_trebuchet':
        attack['element']='PHYSICAL';attack['keyword']='';attack['damage_modifier']=3
    if passive and passive['keyword'] in ('RECRUIT_SKELETON','RECRUIT_IMPERIAL'):
        passive['shield_modifier']=0;passive['damage_modifier']=0;passive['speed_modifier']=0
    if row['id'].startswith('mg_') and not (passive and passive['keyword']=='PICKPOCKET'):
        # The caster's element/heal identifies the card; remove repetitive mage-count defenses.
        passive=None
    elif passive and passive['keyword'] in ('RESIST_ALL','RESIST_MELEE','RESIST_RANGED','RESIST_SPELL','RESIST','COMPANION','FORMATION','OVERSHIELD_ON_DEATH','AUTO_BRACE'):
        passive=None
    if row['id'].startswith('mg_') and attack and attack['keyword']=='SPLASH':attack['keyword']=''
    if row['id'].startswith('mg_novice_'):
        attack['element']='MAGIC';attack['keyword']='';attack['stack_count']=0
    if row['id'] in ('il_blademaster_rio','il_beast_tamer_jason'):
        attack['keyword']='';passive=None
    return {'attack_ability':attack,'defense_ability':None,'passive_ability':passive}

def body_rust(row,identity,refined=False):
    if row['kind']!='creature':return 'None'
    fields=[]
    for key,a in (refined_body(row) if refined else row['body']).items():
        if a is None:render='None'
        else:
            values=[f'attack_type:equipment::AttackType::{a["attack_type"].title()}',f'element:equipment::DamageElement::{a["element"].title()}',f'keyword:{json.dumps(a["keyword"])}',f'resistances:&[{",".join("equipment::DamageElement::"+x.title() for x in a["elemental_resistances"])}]']
            values += [f'{k}:{str(a[k]).lower()}' for k in BODY_FIELDS if k not in ('attack_type','element','keyword','elemental_resistances')]
            render='Some(creatures::Ability {'+', '.join(values)+'})'
        fields.append(key+':'+render)
    traits=next(r['traits'] for r in identity['cards'] if r['id']==row['id'])
    for k in ('attack','hp','armor','speed'):fields.append(f'{k}:{traits[k]}')
    fields.append(f'faction:{json.dumps(traits["faction"])}')
    bare=sorted(k for k,t in row['source_keyword_treatments'].items() if t['mode']=='native_keyword' and (not refined or k!='AUTO_BRACE'))
    if refined and row['id']=='il_lucy_furr':bare.append('LAUNCHABLE')
    fields.append(f'bare_keywords:&[{",".join(json.dumps(k) for k in bare)}]')
    fields.extend([f'subclass:{json.dumps(traits["subclass"])}',f'companions:&[{",".join(json.dumps(x) for x in traits["companions"])}]'])
    result='Some(creatures::Profile {'+', '.join(fields)+'})'
    if not refined:return 'if cfg!(feature="iconic-s25-runtime") {'+body_rust(row,identity,True)+'}else{'+result+'}'
    return result

def source_dependency_files(identity, data_dir=None):
    """Verify immutable provenance witnesses; live core cards are not sealed runtime inputs."""
    data_dir = DATA if data_dir is None else Path(data_dir)
    manifest_path = data_dir / 's25_source_snapshot.json'
    folder = data_dir / 's25_source'
    if manifest_path.is_symlink() or folder.is_symlink():
        raise ValueError('S25 source snapshot cannot use symlinks')
    snapshot = read_json(manifest_path)
    exact(snapshot, ['version', 'source_revision', 'source_digest', 'source_count'], 'source snapshot')
    if type(snapshot['version']) is not int or snapshot['version'] != 1 or not isinstance(snapshot['source_revision'], str) or re.fullmatch('[0-9a-f]{40}', snapshot['source_revision']) is None:
        raise ValueError('Unsupported source snapshot provenance')
    if snapshot['source_digest'] != identity['source_digest'] or type(snapshot['source_count']) is not int or snapshot['source_count'] != identity['source_count'] or snapshot['source_count'] != len(identity['dependencies']):
        raise ValueError('Source snapshot differs from sealed identity')
    result = {}
    for path, expected in identity['dependencies'].items():
        digest(expected)
        if not isinstance(path, str) or not path.startswith('res://') or '..' in path or '\\' in path or not path.endswith('.tres'):
            raise ValueError('Unsafe source dependency')
        file = folder / (expected + '.tres.txt')
        if file.is_symlink() or not file.is_file() or not file.resolve().is_relative_to(folder.resolve()) or hashlib.sha256(file.read_bytes()).hexdigest() != expected:
            raise ValueError('Sealed source witness changed or missing: ' + path)
        result[path] = file
    return result


def load():
    identity=read_json(DATA/'s25_identity.json')
    exact(identity, ['version','source_digest','source_count','cards','dependencies'], 'identity')
    if type(identity['version']) is not int or identity['version']!=5 or type(identity['source_count']) is not int or identity['source_count']!=197:
        raise ValueError('Unsupported source identity')
    digest(identity['source_digest'])
    ids={}
    for index, row in enumerate(identity['cards']):
        exact(row,['id','code','upgrade_code','name','source_sha256','source_path','card_class','source_slots','traits']+(['gear_traits'] if row.get('card_class')=='GEAR' else ['special_profile'] if row.get('card_class')=='SPECIAL' else ['body_profile']),'card identity')
        if not isinstance(row['id'],str) or re.fullmatch('[a-z0-9_]+',row['id']) is None or row['id'] in ids:
            raise ValueError('Invalid/duplicate card identity')
        if row['code']!=2500+index or row['upgrade_code']!=4500+index:
            raise ValueError('Stable identity allocation changed')
        exact(row['traits'],['life','faction','subclass','hp','attack','armor','speed','companions','spell_attack','keywords','rarity'],'source traits')
        if row['traits']['life'] not in ('LIVING','UNDEAD','MECH'):raise ValueError('Unsupported source life state')
        traits=row['traits']
        if traits['rarity'] not in ('COMMON','ODD','RARE','EXOTIC'):raise ValueError('Unsupported source rarity')
        if traits['faction'] not in ('IMPERIAL_LEGION','MAGES_GUILD','BARDS_COLLEGE','SHADOW_LEGION','TRASHFIGHTERS','GOURMET_GUILD') or not isinstance(traits['subclass'],str) or type(traits['spell_attack']) is not bool:
            raise ValueError('Invalid source trait identity')
        for field in ('hp','attack','armor','speed'):integer(traits[field],0,99)
        for field in ('companions','keywords'):
            if not isinstance(traits[field],list) or any(not isinstance(v,str) or not v for v in traits[field]) or len(set(traits[field]))!=len(traits[field]):raise ValueError('Invalid source trait list')
        quoted(row['name']);digest(row['source_sha256']);ids[row['id']]=row
        if row['card_class'] not in ('ICON','MINION','GEAR','SPECIAL') or not isinstance(row['source_slots'],list) or not row['source_slots'] or len(set(row['source_slots']))!=len(row['source_slots']):
            raise ValueError('Invalid source slot coverage')
        if identity['dependencies'].get(row['source_path'])!=row['source_sha256']:raise ValueError('Source definition hash is missing')
    if len(ids)!=197 or list(ids)!=sorted(ids):raise ValueError('Incomplete/unsorted identity allocation')
    original=ROOT/'mods/iconic_elements/third_party/openetg/src/vanilla/cards.csv'
    original_codes={int(line.split('|',1)[0]) for line in original.read_text().splitlines() if line}
    if any(row[key] in original_codes for row in ids.values() for key in ('code','upgrade_code')):
        raise ValueError('S25 identity collides with Original')
    if not isinstance(identity['dependencies'],dict) or not identity['dependencies']:raise ValueError('Missing source dependencies')
    source_dependency_files(identity)
    data=read_json(DATA/'s25_native.json')
    exact(data,['version','catalog_id','source_digest','cards'],'native catalogue')
    if type(data['version']) is not int or data['version']!=4 or data['catalog_id']!=CATALOG or data['source_digest']!=identity['source_digest']:
        raise ValueError('Unsupported native identity')
    seen=set()
    for row in data['cards']:
        exact(row,['id','code','name','kind','element','cost','upgrade_cost','target','effects','text','source_slots','source_slot_treatments','adaptation','globals']+(['gear'] if row.get('kind')=='gear' else ['body','source_keyword_treatments'] if row.get('kind')=='creature' else ['damage_element','attack_type']),'native card')
        id=row['id']
        if id not in ids or id in seen or row['code']!=ids[id]['code'] or row['name']!=ids[id]['name']:
            raise ValueError('Missing/duplicate/mismatched source identity')
        seen.add(id)
        gear=row['kind']=='gear';creature=row['kind']=='creature'
        if row['kind'] not in ('spell','gear','creature') or (ids[id]['card_class'] not in ('ICON','MINION') if creature else ids[id]['card_class']!=('GEAR' if gear else 'SPECIAL')) or row['source_slots']!=ids[id]['source_slots']:raise ValueError('Unsupported authoring shape; no fallback')
        if gear:
            spec=row['gear']
            exact(spec,['slot','attack','hp','armor','speed','attack_type','element','damage_modifier','health_modifier','keyword','keyword_value','elemental_chance_bonus','elemental_stack_immunity','overheals','stack_count'],'gear spec')
            if spec!=ids[id]['gear_traits']:raise ValueError('Equipment differs from its authored source')
            if spec['slot'] not in ('weapon','shield','armor','amulet','potion') or spec['attack_type'] not in ('MELEE','RANGED','SPELL') or spec['element'] not in ('PHYSICAL','FIRE','FROST','STORM','POISON','SHRED','HEAL'):raise ValueError('Unsupported gear profile')
            if spec['keyword'] not in ('','STUN','BURN_ON_HIT','PIP_MELEE','FIRE_IMMUNE','SANGUINE_BLADES','SHIELD_BREAK','REGENERATE','RESIST_SPELL','DODGE','POISON_BLADES','ROTBORN','UNTARGETABLE'):raise ValueError('Unsupported gear keyword')
            for field in ('attack','hp','armor','speed','damage_modifier','health_modifier','stack_count'):integer(spec[field],0,99)
            for field in ('keyword_value','elemental_chance_bonus'):integer(spec[field],-1,200)
            if any(type(spec[f]) is not bool for f in ('elemental_stack_immunity','overheals')):raise ValueError('Invalid gear flags')
            if row['effects']!=[{'op':'equip','amount':1}] or row['globals']:raise ValueError('Equipment must use its own resolver')
        elif creature:
            if row['body']!=ids[id]['body_profile'] or row['effects'] or row['globals'] or row['target']!='none':raise ValueError('Creature differs from source profile')
            validate_body(row['body'])
            claimed={a['keyword'] for a in row['body'].values() if a}
            extra=set(ids[id]['traits']['keywords'])-claimed
            if set(row['source_keyword_treatments'])!=extra:raise ValueError('Missing legacy keyword treatment')
            for key,treatment in row['source_keyword_treatments'].items():
                exact(treatment,['mode','reason'],'legacy keyword treatment')
                if (id,key,treatment['mode']) not in {('il_beast_tamer_jason','RESIST_MELEE','inactive_legacy'),('gg_cheese_artisan_natalie','ATTACK_EQUALS_HALF_HP','native_keyword')}:raise ValueError('Unreviewed orphan keyword')
                quoted(treatment['reason'])
        elif row['damage_element'] not in ('PHYSICAL','MAGIC','FIRE','FROST','STORM','POISON','HEX','SHRED','HEAL','SANGUINE','NONE') or row['attack_type'] not in ('MELEE','RANGED','SPELL'):raise ValueError('Unsupported special damage profile')
        elif {k:row[k] for k in ('damage_element','attack_type')}!=ids[id]['special_profile']:raise ValueError('Special damage profile differs from authored source')
        elif 'special_ability' not in row['source_slots'] or any(slot not in ('special_ability','attack_ability') for slot in row['source_slots']):raise ValueError('Unsupported special shape')
        if not isinstance(row['source_slot_treatments'],dict) or set(row['source_slot_treatments'])!=set(row['source_slots']):raise ValueError('Missing slot treatment')
        for slot,treatment in row['source_slot_treatments'].items():
            exact(treatment,['mode','reason'],'slot treatment')
            if treatment['mode']!=(('native_equipment' if slot=='gear_ability' else 'inactive_legacy') if gear else 'native_creature' if creature else 'native_program' if slot=='special_ability' else 'inactive_legacy'):raise ValueError('Unsupported source slot treatment')
            quoted(treatment['reason'])
        integer(row['element'],1,12);integer(row['cost'],1,75);integer(row['upgrade_cost'],1,75)
        if not isinstance(row['globals'],list):raise ValueError('Invalid global programs')
        for effect in row['globals']:
            exact(effect,['op','amount','repeat'],'global effect')
            if effect['op'] not in ('eclipse','quanta','drain','noxmist','surge_fire','surge_frost','surge_storm','necromancy','grave_rob'):raise ValueError('Unsupported global effect')
            integer(effect['amount'],1,99);integer(effect['repeat'],1,10)
            if effect['op'].startswith('surge_') and (effect['amount'],effect['repeat'])!=(2,1):raise ValueError('Surge program has fixed two-damage/current-turn shape')
            if effect['op']=='necromancy' and (effect['amount'],effect['repeat'])!=(1,1):raise ValueError('Necromancy has one ordered selection program')
        if row['target'] not in ('enemy_creature','enemy_creatures','ally_creature','ally_creatures','all_creatures','none','own_grave_creature','either_creature'):raise ValueError('Unsupported target policy')
        if not isinstance(row['effects'],list) or len(row['effects'])>8 or not creature and not row['effects'] and not row['globals']:raise ValueError('Missing/too many effects')
        for effect in row['effects']:
            op=effect.get('op') if isinstance(effect,dict) else None
            if op in ('buff_attack','buff_hp','buff_armor','buff_resist','buff_dodge','buff_speed','buff_spell'):
                exact(effect,['op','amount','turns'],'timed buff');integer(effect['amount'],1,99);integer(effect['turns'],0,20)
            elif op=='pips':
                exact(effect,['op','element','amount','chance'],'element pips')
                if effect['element'] not in ('Fire','Frost','Storm','Poison','Hex','Shred','Bleed'):raise ValueError('Unknown element')
                integer(effect['amount'],1,99);integer(effect['chance'],100,100)
            elif op in ('band_damage','band_element'):
                exact(effect,['op','core','near','far']+(['element'] if op=='band_element' else []),'band damage')
                if op=='band_element' and effect['element'] not in ('Fire','Frost','Storm','Poison','Hex','Shred','Bleed'):raise ValueError('Unknown band element')
                for key in ('core','near','far'):integer(effect[key],0,99)
            elif op=='heal_repeat':
                exact(effect,['op','amount','repeat'],'healing pulse');integer(effect['amount'],1,99);integer(effect['repeat'],1,10)
            else:
                exact(effect,['op','amount'],'effect')
                if op not in ('strip','attack_stance','steal','equip','damage','revive','ritual','poison_damage','true_damage','delay','max_heal','heal_cleanse','cleanse','overheal','recall','enemy_delay','neighbor_damage','heal'):raise ValueError('Unsupported effect; no fallback')
                integer(effect['amount'],1,12 if op in ('delay','enemy_delay') else 99)
                if op in ('revive','ritual','recall','max_heal','cleanse') and effect['amount']!=1:raise ValueError('Unsupported parameter for whole-state operation')
        quoted(row['text']);quoted(row['adaptation'])
    data['cards'].sort(key=lambda row:row['code'])
    return identity,data

@functools.lru_cache(maxsize=1)
def source_traits():
    return {r['id']:r['traits'] for r in read_json(DATA/'s25_identity.json')['cards']}

@functools.lru_cache(maxsize=1)
def source_codes():
    return {r['id']:r['code'] for r in read_json(DATA/'s25_identity.json')['cards']}

@functools.lru_cache(maxsize=1)
def classic_rows():
    rows=[]
    for line in (ROOT/'mods/iconic_elements/third_party/openetg/src/vanilla/cards.csv').read_text().splitlines():
        c=line.split('|')
        if int(c[0])>=3000 or 'token' in c[-1] or c[1].startswith('Mark of '):continue
        rows.append({'code':int(c[0]),'name':c[1],'kind':int(c[3]),'cost':int(c[5].split(':')[0]),'attack':int(c[6] or 0),'hp':int(c[7] or 0)})
    return rows

def balanced_cost(row):
    # The source game's 1/2/3 creature and flat-1 gear prices are not quanta prices.
    if row['kind']=='creature':
        a,h=source_traits()[row['id']]['attack'],source_traits()[row['id']]['hp']
        peers=sorted((c for c in classic_rows() if c['kind']==4),key=lambda c:(abs(c['attack']-a)*2+abs(c['hp']-h),c['code']))[:3]
        base=sorted(c['cost'] for c in peers)[1]
        armor=source_traits()[row['id']]['armor']
        premium=(armor+1)//2 + int(bool(activation(row)))
        return min(13,max(row['cost']+1,base+premium))
    if row['kind']=='gear':
        g=row['gear'];budget=g['attack']+g['damage_modifier']+g['hp']/2+g['armor']*2
        return min(7,max(2,1+int((budget+2)//3)+int(bool(g['keyword']))))
    # Whole-board effects get the same higher-cost treatment as Classic sweep spells.
    strength=sum(e.get('amount',e.get('core',0)) for e in row['effects'])
    mass=row['target'] in ('all_creatures','enemy_creatures','ally_creatures')
    return min(15,max(row['cost']+1,(strength+2)//3+int(mass)*2))

def activation(row):
    if row['kind']!='creature':return None
    codes=source_codes()
    if row['id']=='sl_bonehunter_squatch':return ('summon('+str(codes['sl_skeleton_warrior'])+')',2,2,'Recruit Skeleton')
    if row['id']=='il_empress_rachel':return ('summon('+str(codes['il_legion_recruit'])+')',2,4,'Recruit Legion Recruit')
    if row['id'].startswith('mg_novice_'):return None
    if row['id'] in ('il_blademaster_rio','il_beast_tamer_jason'):return ('iconic_s25',3,4,'Bladestorm' if row['id']=='il_blademaster_rio' else 'Whip')
    a=refined_body(row)['attack_ability']
    if a and a['element']=='HEAL':return ('iconic_s25',2,3 if row['id'].startswith('gg_') else row['element'],'Heal')
    if any(a and a['keyword']=='RAISE_DEAD' for a in refined_body(row).values()):return ('raise',3,row['element'],'Raise Dead')
    if row['id']=='il_imperial_trebuchet':return ('catapult',2,4,'Catapult')
    if any(a and a['keyword']=='PICKPOCKET' for a in refined_body(row).values()):return ('pickpocket',4,row['element'],'Pickpocket')
    return mage_cast(row)

def balance_metadata(identity,data):
    classic=classic_rows();rows=[]
    for r in data['cards']:
        peers=[]
        if r['kind']=='creature':
            a,h=source_traits()[r['id']]['attack'],source_traits()[r['id']]['hp']
            peers=sorted((c for c in classic if c['kind']==4),key=lambda c:(abs(c['attack']-a)*2+abs(c['hp']-h),c['code']))[:3]
        cast=activation(r)
        rows.append({'source_id':r['id'],'old_cost':r['cost'],'cost':balanced_cost(r),'classic_stat_neighbors':peers,'activation':{'name':cast[3],'cost':cast[1],'element':cast[2]} if cast else None})
    refs={c['name']:c for c in classic if c['name'] in ['Firefly Queen','Pharaoh','Catapult','Fire Bolt','Steal','Skeleton','Minor Vampire']}
    return json.dumps({'version':1,'classic_sha256':hashlib.sha256((ROOT/'mods/iconic_elements/third_party/openetg/src/vanilla/cards.csv').read_bytes()).hexdigest(),'activation_references':refs,'cards':rows},ensure_ascii=False,sort_keys=True,indent=2)+'\n'

def mage_cast(row):
    if row['kind']!='creature' or not row['id'].startswith('mg_'):return None
    a=refined_body(row)['attack_ability']
    if not a:return None
    return {'FIRE':('v_firebolt(3)',3,6,'Fire Bolt'),'FROST':('v_icebolt(2)',2,7,'Ice Bolt'),'STORM':('lightning',2,12,'Lightning')}.get(a['element'])

def refined_text(row):
    if row['id']=='mg_special_arcane_barrier':return 'All allied creatures gain immaterial for two of their owner turns.'
    if row['id']=='tf_enchanted_earth_corset':return 'Wearer gains immaterial while equipped.'
    staff={'mg_flame_staff':'Fire Bolt (3 Fire)','mg_storm_staff':'Lightning Bolt (2 Aether)','mg_frost_staff':'Ice Lance (2 Water)','mg_heal_staff':'Mend (1 Light)'}
    if row['id'] in staff:return 'Wearer gains '+staff[row['id']]+'.'
    if row['id'].startswith('mg_novice_'):return 'Psionic: attack deals spell damage, bypassing shields.'
    if row['kind']!='creature':
        text=row['text']
        for old,new in [('fire pips','Burn stacks'),('poison pips','poison stacks'),('frost pips','frozen stacks')]:text=re.sub(old,new,text,flags=re.IGNORECASE)
        return text
    body=refined_body(row);a=body['attack_ability'];parts=[]
    cast=activation(row)
    if cast:parts.append(cast[3]+' ('+str(cast[1])+' '+{1:'Entropy',2:'Death',3:'Gravity',4:'Earth',5:'Life',6:'Fire',7:'Water',8:'Light',9:'Air',10:'Time',11:'Darkness',12:'Aether'}[cast[2]]+')')
    names={'FIRE':'Burn','FROST':'Freeze','POISON':'Poison','STORM':'Storm','HEX':'Hex','HEAL':'Heal','SHRED':'Shred','SANGUINE':'Bleed'}
    if a and a['element'] in names:parts.append(names[a['element']]+' '+str(max(1,a['stack_count'])) if a['element']!='HEAL' else 'Heal allies')
    descriptions={'MOMENTUM':'Momentum: bypass shields','LAUNCHER':'Catapult (2 Earth): launch an ally using its HP, poison and frozen state; Launchable allies survive','RECYCLE':'Salvage destroyed enemy permanents once per opposing turn','PICKPOCKET':'Steal a random enemy hand card; choose a specific card only while it is visible','RECRUIT_SKELETON':'Summon a Skeleton Warrior','RECRUIT_IMPERIAL':'Summon a Legion Recruit','SPLASH':'Splash','DOUBLE_HEALING':'Double healing'}
    for ability in body.values():
        if ability and ability['keyword']:
            k=ability['keyword']
            if row['id'].startswith('mg_') and k=='SPLASH':continue
            if k not in ('RECOIL','REPAIR'):parts.append(descriptions.get(k,k.replace('_',' ').title()))
    return '; '.join(dict.fromkeys(parts)) or 'Creature'

def render(identity,data):
    canonical=json.dumps({'definitions':data,'engine_sources':kernel_hashes()},ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()
    content_digest=hashlib.sha256(canonical).hexdigest()
    out=['// Generated by generate_s25_native.py. No fallback or runtime-authored programs.',
         f'pub const SOURCE_DIGEST: &str = {quoted(identity["source_digest"])};',
         f'pub const CONTENT_DIGEST: &str = {quoted(content_digest)};',
         f'pub const SOURCE_COUNT: usize = {identity["source_count"]};',
         f'pub const CATALOG_ID: &str = {quoted(CATALOG)};',
         'pub static DEFINITIONS: &[Definition] = &[']
    for index,row in enumerate(data['cards']):
        operations=[]
        simple={'strip':'Strip','attack_stance':'AttackStance','steal':'Steal','equip':'Equip','damage':'Damage','revive':'Revive','ritual':'Ritual','poison_damage':'PoisonDamage','true_damage':'TrueDamage','delay':'Delay','max_heal':'MaxHeal','heal_cleanse':'HealCleanse','cleanse':'Cleanse','overheal':'Overheal','recall':'Recall','enemy_delay':'EnemyDelay','neighbor_damage':'NeighborDamage','heal':'Heal'}
        buffs={'buff_attack':'Attack','buff_hp':'Hp','buff_armor':'Armor','buff_resist':'Resist','buff_dodge':'Dodge','buff_speed':'Speed','buff_spell':'SpellAttack'}
        for effect in row['effects']:
            op=effect['op']
            if op in simple:operations.append(f'Op::{simple[op]}({effect["amount"]})')
            elif op in buffs:operations.append(f'Op::Buff(BuffKind::{buffs[op]},{effect["amount"]},{effect["turns"]})')
            elif op=='pips':operations.append(f'Op::Pips(Element::{effect["element"]},{effect["amount"]},{effect["chance"]})')
            elif op=='band_element':operations.append(f'Op::BandElement(Element::{effect["element"]},{effect["core"]},{effect["near"]},{effect["far"]})')
            elif op=='band_damage':operations.append(f'Op::BandDamage({effect["core"]},{effect["near"]},{effect["far"]})')
            elif op=='heal_repeat':operations.append(f'Op::HealRepeat({effect["amount"]},{effect["repeat"]})')
        effects=', '.join(operations)
        target={"enemy_creature":"Enemy","enemy_creatures":"AllEnemies","ally_creature":"Ally","ally_creatures":"AllAllies","all_creatures":"AllCreatures","none":"None","own_grave_creature":"OwnGrave","either_creature":"Either"}[row["target"]]
        global_ops=", ".join(f'GlobalOp::{ {"eclipse":"Eclipse","quanta":"Quanta","drain":"Drain","noxmist":"Noxmist","surge_fire":"SurgeFire","surge_frost":"SurgeFrost","surge_storm":"SurgeStorm","necromancy":"Necromancy","grave_rob":"GraveRob"}[e["op"]] }({e["amount"]},{e["repeat"]})' for e in row["globals"])
        gear='None'
        if row['kind']=='gear':
            z=row['gear']
            gear='Some(equipment::Spec { '+', '.join([f'slot:equipment::Slot::{z["slot"].title()}',f'attack_type:equipment::AttackType::{z["attack_type"].title()}',f'element:equipment::DamageElement::{z["element"].title()}',f'keyword:{json.dumps(z["keyword"])}']+[f'{k}:{str(z[k]).lower()}' for k in ('attack','hp','armor','speed','damage_modifier','health_modifier','keyword_value','elemental_chance_bonus','elemental_stack_immunity','overheals','stack_count')])+' })'
        damage_element=row.get('damage_element','PHYSICAL').title()
        attack_type=row.get('attack_type','MELEE').title()
        body=body_rust(row,identity)
        if row['kind']=='creature':
            cast=activation(row)
            hit=f'Skill::iconic_s25({index})'
            if any(a and a['keyword']=='LIFESTEAL' for a in refined_body(row).values()):hit+=',Skill::vampire'
            native_cast=cast and cast[0] not in ('raise','catapult','pickpocket')
            skill=(f'iconic_s25({index})' if cast and cast[0]=='iconic_s25' else cast[0]) if cast else ''
            activations=f'(Event::Cast,&[Skill::{skill}]),' if native_cast else ''
            if cast and cast[3] in ('Heal','Bladestorm','Whip'):hit=''
            skills=f'if cfg!(feature="iconic-s25-runtime") {{&[{activations}(Event::Hit,&[{hit}])]}}else{{&[]}}'
        else:skills=f'&[(Event::Cast,&[Skill::iconic_s25({index})])]'

        out.append(f'Definition {{ code:{row["code"]}, source_id:{quoted(row["id"])}, name:{quoted(row["name"])}, element:{row["element"]}, cost:if cfg!(feature="iconic-s25-runtime") {{{balanced_cost(row)}}}else{{{row["cost"]}}}, upgrade_cost:{row["upgrade_cost"]}, target:Target::{target}, gear:{gear}, body:{body}, damage_element:equipment::DamageElement::{damage_element}, attack_type:equipment::AttackType::{attack_type}, globals:&[{global_ops}], effects:&[{effects}], text:if cfg!(feature="iconic-s25-runtime") {{{quoted(refined_text(row))}}}else{{{quoted(row["text"])}}}, skills:{skills} }},')
    out += ['];', 'pub static SOURCE_LIFE: &[(i16,Life)] = &[']
    out += [f'({row["code"]},Life::{ {"LIVING":"Living","UNDEAD":"Undead","MECH":"Mech"}[row["traits"]["life"]] }),' for row in identity['cards']]
    out += ['];', 'pub static SOURCE_META: &[(i16,SourceClass,i8,i16)] = &[']
    out += [f'({row["code"]},SourceClass::{ {"ICON":"Icon","MINION":"Minion","GEAR":"Gear","SPECIAL":"Special"}[row["card_class"]] },{ {"COMMON":0,"ODD":1,"RARE":2,"EXOTIC":3}[row["traits"]["rarity"]] },{row["traits"]["armor"]}),' for row in identity['cards']]
    out += ['];', 'pub static SOURCE_SHADOW: &[i16] = &[', ','.join(str(row['code']) for row in identity['cards'] if row['traits']['faction']=='SHADOW_LEGION'), '];', 'pub static SOURCE_SPEED: &[(i16,i16,bool)] = &[']
    out += [f'({row["code"]},{row["traits"]["speed"]},{str(row["traits"]["spell_attack"]).lower()}),' for row in identity['cards']]
    casts=[(row['code'],activation(row)) for row in data['cards'] if activation(row)]
    cast_cost='match d.code {'+','.join(str(code)+'=>'+str(c[1]) for code,c in casts)+',_=>0}'
    cast_element='match d.code {'+','.join(str(code)+'=>'+str(c[2]) for code,c in casts)+',_=>0}'
    out += ['];', f'const CARD_COUNT: usize = {len(data["cards"])*2};', 'const fn compile_cards() -> [Card; CARD_COUNT] {',
            'let mut cards = [crate::card::OrigSet.data[0]; CARD_COUNT]; let mut i=0;',
            'while i<DEFINITIONS.len() { let d=&DEFINITIONS[i]; let base=Card { code:d.code,nameidx:0,namelen:0,kind:if d.body.is_some() {Kind::Creature}else{Kind::Spell},element:d.element,rarity:2,attack:if let Some(b)=d.body {b.attack as i8}else{0},health:if let Some(b)=d.body {b.hp as i8}else{0},cost:d.cost,costele:d.element,cast:CAST_COST,castele:CAST_ELEMENT,flagidx:0,statidx:0,statlen:0,skillidx:0,skilllen:0 }; cards[i]=base; cards[i+DEFINITIONS.len()]=Card {code:d.code+2000,cost:d.upgrade_cost,..base}; i+=1; } cards }',
            'pub static CARDS: [Card; CARD_COUNT] = compile_cards();',
            'const TOTAL_COUNT: usize = crate::card::OrigSet.data.len()+CARD_COUNT;',
            'const fn combined_cards() -> [Card; TOTAL_COUNT] {',
            'let mut out=[crate::card::OrigSet.data[0]; TOTAL_COUNT]; let mut i=0; while i<crate::card::OrigSet.data.len(){out[i]=crate::card::OrigSet.data[i];i+=1;} let mut j=0;while j<CARD_COUNT {out[i+j]=CARDS[j];j+=1;} i=1;while i<TOTAL_COUNT {let row=out[i];let mut j=i;while j>0 && out[j-1].code>row.code {out[j]=out[j-1];j-=1;}out[j]=row;i+=1;} out }',
            'pub static DEVELOPMENT_SET: Cards = Cards { set:CardSet::Original, data:&combined_cards() };',
            'pub const RESOURCE_CODES:[i16;13]=[1002,1100,1200,1300,1400,1500,1600,1700,1800,1900,2000,2100,2200];',
            'const fn sealed_cards()->[Card;DEFINITIONS.len()+crate::card::OrigSet.data.len()] { let mut out=[crate::card::OrigSet.data[0];DEFINITIONS.len()+crate::card::OrigSet.data.len()];let mut i=0;while i<DEFINITIONS.len(){out[i]=CARDS[i];i+=1;}let mut j=0;while j<crate::card::OrigSet.data.len(){let c=crate::card::OrigSet.data[j];out[i]=c;i+=1;j+=1;}i=1;while i<out.len(){let row=out[i];let mut j=i;while j>0 && out[j-1].code>row.code{out[j]=out[j-1];j-=1;}out[j]=row;i+=1;}out }',
            'pub static SEALED_SET:Cards=Cards{set:CardSet::Original,data:&sealed_cards()};']
    return ('\n'.join(out)+'\n').replace('CAST_COST','if cfg!(feature="iconic-s25-runtime") {'+cast_cost+'}else{0}').replace('CAST_ELEMENT','if cfg!(feature="iconic-s25-runtime") {'+cast_element+'}else{0}')

def reward_metadata(identity,data):
    sources={row['code']:row for row in identity['cards']}
    rows=[]
    for row in data['cards']:
        source=sources[row['code']];traits=source['traits'];body=refined_body(row) if row.get('body') else None
        item={'code':row['code'],'source_id':row['id'],'source_class':source['card_class'],'source_rarity':['COMMON','ODD','RARE','EXOTIC'].index(traits['rarity']),'name':row['name'],'kind':'creature' if body else 'gear' if row.get('gear') else 'spell','element':row['element'],'cost':balanced_cost(row),'cost_element':row['element'],'attack':traits['attack'] if body else 0,'hp':traits['hp'] if body else 0,'life':traits['life'],'description':refined_text(row),'text':refined_text(row),'flags':[],'skills':{},'abilities':[],'cast_cost':0,'cast_element':0}
        if body:
            body.update({key:copy.deepcopy(traits[key]) for key in ['attack','hp','armor','speed','faction','subclass','companions']})
            body['bare_keywords']=sorted(key for key,treatment in row['source_keyword_treatments'].items() if treatment['mode']=='native_keyword' and key!='AUTO_BRACE')
            if row['id']=='il_lucy_furr':body['bare_keywords'].append('LAUNCHABLE')
            item['body_profile']=body
        if row.get('gear'):
            item['gear_profile']=copy.deepcopy(row['gear']);item['gear_profile']['slot']=item['gear_profile']['slot'].upper()
        if not body and not row.get('gear'):item['special_profile']={'damage_element':row['damage_element'],'attack_type':row['attack_type']}
        cast=activation(row)
        if cast:
            item['cast_cost'],item['cast_element']=cast[1:3]
            name=cast[3]
            item['skills']={'Cast':cast[0]};item['abilities']=[{'event':'Cast','names':[name]}]
        if row['id']=='il_imperial_trebuchet':
            item['cast_cost']=2;item['cast_element']=4;item['skills']={'Cast':'catapult'};item['abilities']=[{'event':'Cast','names':['Catapult']}]
        rows.append(item)
    return json.dumps({'version':1,'source_digest':identity['source_digest'],'cards':rows},ensure_ascii=False,sort_keys=True,indent=2)+'\n'

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--output',type=Path);parser.add_argument('--reward-output',type=Path);parser.add_argument('--balance-output',type=Path);args=parser.parse_args()
    identity,data=load();result=render(identity,data)
    if args.reward_output:args.reward_output.write_text(reward_metadata(identity,data))
    if args.balance_output:args.balance_output.write_text(balance_metadata(identity,data))
    if args.output:
        args.output.write_text(result)
        for path in list(source_dependency_files(identity).values()) + [ROOT / path for path in KERNEL_FILES]:
            print('cargo:rerun-if-changed=' + str(path))
    print(f'S25_NATIVE_SOURCE PASS: {len(data["cards"])}/{identity["source_count"]} mapped; development catalogue only')
if __name__=='__main__':main()
