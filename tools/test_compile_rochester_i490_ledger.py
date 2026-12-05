import unittest
from compile_rochester_i490_ledger import build, canonical, connector_issues

def edge(i,a,b,name='I-490',kind='freeway',flow='FT'):
    return dict(id=i,source=i,a=a,b=b,road=name,**{'class':kind},flow=flow,fork='',fork_role='',tile='0,0')
def obs(i,n=2):
    return dict(source_row=i,station_fraction=.5,from_fraction=0.,to_fraction=1.,flags=[],fork='',ris_oid=42,
                native_through_lanes=n,source_lanes=n,native_aux_joined=False,native_lane_width_m=3.70,source_lane_width_m=3.75,
                frame_start_xz=[0,0],frame_end_xz=[10,0],native_perpendicular_paved_width_m=9.,source_total_paved_width_m=9.5,
                native_positive_shift_m=0.,native_strip_code=8*n+5,native_aux_configured=0)
class LedgerTests(unittest.TestCase):
    def setUp(self):
        self.rows={e['id']:e for e in [
            edge('a','0,0,0','1000,0,0'),edge('b','1000,0,0','2500,0,0'),
            edge('underside','1000,0,100','1000,400,100','Unnamed','ramp'),
            edge('spur','1000,0,0','1000,400,0','Unnamed','local'),
            edge('back','2500,200,0','0,200,0',flow='TF')]}
    def test_topology_not_name_or_xy(self):
        g=build(self.rows,{'all_records':[obs('a'),obs('b')]})
        self.assertEqual(1,g['summary']['branch_rows']);self.assertIn('spur/+1',g['arcs']);self.assertNotIn('underside/+1',g['arcs'])
        self.assertEqual('0,200,0',g['arcs']['back/-1']['a'])
    def test_chain_not_reset_at_row_and_no_invented_turn(self):
        g=build(self.rows,{'all_records':[obs('a'),obs('b')]});r=g['arcs']['b/+1']
        self.assertEqual(10.0,r['s0_m']);self.assertEqual([3.75,7.5],r['native_slices'][0]['expected_and_native_lane_intervals'][1]['inventory_interval_m'])
        self.assertIsNone(g['arcs']['a/+1']['lane_successors'])
        self.assertEqual(['b/+1','spur/+1'],g['arcs']['a/+1']['road_successors'])
    def test_independent_entrance_not_replaceable_by_alternate_route(self):
        # Two entrances connect the same approach/departure. Plain reachability
        # stays green after deleting one; the independently named movement must fail.
        self.rows['other']=edge('other','1000,0,0','1000,400,0','Second entrance','ramp')
        witness=[{'id':'known-entrance','ordered_arcs':[{'arc':'a/+1'},{'arc':'spur/+1','name':'Unnamed'}]}]
        def current():return build(self.rows,{'all_records':[]})
        self.assertFalse(connector_issues(current(),witness))
        self.rows['spur']['road']='Same geometry, new display name'
        self.assertFalse(connector_issues(current(),witness))
        dropped=current();del dropped['arcs']['spur/+1']
        self.assertTrue(connector_issues(dropped,witness))
        del self.rows['spur'];g=current()
        self.assertIn('other/+1',g['arcs']['a/+1']['road_successors'])
        self.assertTrue(connector_issues(g,witness))
    def test_unreported_apron_is_not_silently_covered(self):
        s=obs('a');s['from_fraction']=.2;s['to_fraction']=.9
        g=build(self.rows,{'all_records':[s]})
        self.assertEqual([[0.,2.],[9.,10.]],g['arcs']['a/+1']['uncovered_strip_stations_m'])
    def test_deterministic(self):
        a=build(self.rows,{'all_records':[obs('a'),obs('b')]});b=build(dict(reversed(self.rows.items())),{'all_records':[obs('b'),obs('a')]})
        self.assertEqual(canonical(a),canonical(b))
if __name__=='__main__':unittest.main()
