"""Authoring rejects missing source treatment and stale/unsupported programs."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import shutil
import unittest

MODULE = Path(__file__).resolve().parents[1] / 'generate_s25_native.py'
spec = importlib.util.spec_from_file_location('s25_generator', MODULE)
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)

class AuthoringTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix='s25-authoring-')
        self.old = generator.DATA
        self.data = Path(self.directory.name)
        for name in ('s25_identity.json', 's25_native.json'):
            (self.data / name).write_bytes((self.old / name).read_bytes())
        generator.DATA = self.data
    def tearDown(self):
        generator.DATA = self.old
        self.directory.cleanup()
    def mutate(self, name, fn):
        path = self.data / name
        value = json.loads(path.read_text())
        fn(value)
        path.write_text(json.dumps(value))
    def test_duplicate_json_fields_are_rejected_before_schema_interpretation(self):
        (self.data / 's25_native.json').write_text('{"version":1,"version":2}')
        with self.assertRaisesRegex(ValueError, 'Duplicate JSON field'):
            generator.load()
    def test_complete_programs_remain_gated_and_source_owned(self):
        identity, data = generator.load()
        self.assertEqual(len(identity['cards']), 197)
        self.assertEqual(len(data['cards']), 197)
        self.assertIn('iconic_s25_development_v1', generator.render(identity, data))
        self.assertNotIn('iconic_s25_v1', generator.render(identity, data))
    def test_unknown_effect_and_missing_program_cannot_fall_back(self):
        for change in ({'op': 'lightning_fallback', 'amount': 3}, None):
            original = (self.data / 's25_native.json').read_text()
            self.mutate('s25_native.json', lambda data: data['cards'][0].update(effects=[] if change is None else [change]))
            with self.assertRaises(ValueError): generator.load()
            (self.data / 's25_native.json').write_text(original)
    def test_inactive_legacy_resource_must_be_recorded_without_adding_damage(self):
        identity, data = generator.load()
        row = next(c for c in data['cards'] if c['id'] == 'il_special_arrow_volley')
        self.assertEqual(row['effects'], [{'op': 'damage', 'amount': 3}])
        self.assertEqual(row['source_slot_treatments']['attack_ability']['mode'], 'inactive_legacy')
        self.mutate('s25_native.json', lambda data: next(c for c in data['cards'] if c['id'] == row['id'])['source_slot_treatments'].pop('attack_ability'))
        with self.assertRaises(ValueError): generator.load()
    def test_allocation_cannot_rename_or_reassign_an_existing_identity(self):
        self.mutate('s25_identity.json', lambda data: data['cards'][0].update(code=1100))
        with self.assertRaises(ValueError): generator.load()
    def test_changed_source_is_rejected_until_mapping_is_reconciled(self):
        def change(data):
            row=data['cards'][0]
            row['source_sha256']='0'*64
            data['dependencies'][row['source_path']]='0'*64
        self.mutate('s25_identity.json', change)
        with self.assertRaisesRegex(ValueError, 'Authored source changed'): generator.load()
    def test_boolean_cost_and_extra_fields_are_not_integer_or_extension_inputs(self):
        original=(self.data / 's25_native.json').read_text()
        for change in ({'cost': True}, {'extra': 'arbitrary skills'}):
            self.mutate('s25_native.json', lambda data: data['cards'][0].update(change))
            with self.assertRaises(ValueError): generator.load()
            (self.data / 's25_native.json').write_text(original)
    def test_source_trait_numbers_flags_and_lists_have_strict_types(self):
        original=(self.data/'s25_identity.json').read_text()
        for change in ({'hp': True}, {'spell_attack':1}, {'life':'robot'}, {'keywords':['X','X']}, {'faction':'another season'}, {'rarity':'LEGENDARY'}):
            self.mutate('s25_identity.json',lambda data:data['cards'][0]['traits'].update(change))
            with self.assertRaises(ValueError):generator.load()
            (self.data/'s25_identity.json').write_text(original)
    def test_native_content_digest_binds_the_engine_kernel_as_well_as_data(self):
        identity, data = generator.load()
        before = generator.render(identity, data)
        with tempfile.TemporaryDirectory(prefix='s25-kernel-') as directory:
            root = Path(directory)
            for name in generator.KERNEL_FILES:
                target = root/name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(generator.ROOT/name, target)
            game = root/'mods/iconic_elements/third_party/openetg/src/rs/src/game.rs'
            game.write_text(game.read_text()+'\n// changed native implementation\n')
            original = generator.ROOT
            try:
                generator.ROOT = root
                after = generator.render(identity, data)
            finally:
                generator.ROOT = original
        self.assertNotEqual(before.splitlines()[2], after.splitlines()[2])
    def test_equipment_cannot_invent_source_stats_or_hide_legacy_attack_resources(self):
        before=(self.data/'s25_native.json').read_text()
        for field,value in [('armor',True),('keyword','future_keyword'),('slot','sixth_slot'),('damage_modifier',9)]:
            self.mutate('s25_native.json',lambda data:next(r for r in data['cards'] if r['kind']=='gear')['gear'].update({field:value}))
            with self.assertRaises(ValueError):generator.load()
            (self.data/'s25_native.json').write_text(before)
        self.mutate('s25_native.json',lambda data:next(r for r in data['cards'] if r['kind']=='gear' and 'attack_ability' in r['source_slots'])['source_slot_treatments']['attack_ability'].update(mode='native_equipment'))
        with self.assertRaises(ValueError):generator.load()
    def test_special_damage_profile_is_owned_by_source_and_cannot_be_inferred_from_quanta_affinity(self):
        self.mutate('s25_native.json',lambda data:next(r for r in data['cards'] if r['kind']=='spell').update(damage_element='future_element'))
        with self.assertRaises(ValueError):generator.load()
    def test_creature_ability_slots_and_orphan_keywords_require_explicit_supported_treatment(self):
        original=(self.data/'s25_native.json').read_text()
        self.mutate('s25_native.json',lambda data:next(r for r in data['cards'] if r['kind']=='creature')['body']['attack_ability'].update(keyword='NO_NATIVE_HANDLER'))
        with self.assertRaises(ValueError):generator.load()
        (self.data/'s25_native.json').write_text(original)
        self.mutate('s25_native.json',lambda data:next(r for r in data['cards'] if r['id']=='il_beast_tamer_jason')['source_keyword_treatments'].clear())
        with self.assertRaises(ValueError):generator.load()
    def test_creature_shapes_cannot_enter_before_their_runtime_handler(self):
        identity=json.loads((self.data/'s25_identity.json').read_text())
        native=json.loads((self.data/'s25_native.json').read_text())
        card=next(r for r in native['cards'] if r['kind']=='creature')
        source=next(r for r in identity['cards'] if r['id']==card['id'])
        card['body']['attack_ability']['damage_pattern']=1
        source['body_profile']['attack_ability']['damage_pattern']=1
        (self.data/'s25_identity.json').write_text(json.dumps(identity))
        (self.data/'s25_native.json').write_text(json.dumps(native))
        with self.assertRaisesRegex(ValueError,'Unimplemented creature stat/area shape'):generator.load()
    def test_native_content_digest_changes_when_balance_changes(self):
        identity, data=generator.load()
        before=generator.render(identity, data)
        other=copy.deepcopy(data)
        other['cards'][0]['cost']+=1
        self.assertNotEqual(before.splitlines()[2], generator.render(identity, other).splitlines()[2])

    def test_operative_top_level_bodyweight_is_admitted_without_enabling_arbitrary_orphans(self):
        identity, data = generator.load()
        row=next(c for c in data['cards'] if c['id']=='gg_cheese_artisan_natalie')
        self.assertEqual(row['source_keyword_treatments']['ATTACK_EQUALS_HALF_HP']['mode'],'native_keyword')
        self.assertIn('bare_keywords:&["ATTACK_EQUALS_HALF_HP"]',generator.render(identity,data))
        self.mutate('s25_native.json',lambda d:next(c for c in d['cards'] if c['id']==row['id'])['source_keyword_treatments']['ATTACK_EQUALS_HALF_HP'].update(mode='inactive_legacy'))
        with self.assertRaisesRegex(ValueError,'Unreviewed orphan'):generator.load()

if __name__ == '__main__': unittest.main()
