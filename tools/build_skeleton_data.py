import xml.etree.ElementTree as ET
import re
import os

def build():
    svg_path = 'test_skeleton.svg'
    tree = ET.parse(svg_path)
    root = tree.getroot()
    layer3 = root.find('.//*[@id=\'layer3\']')
    if layer3 is None:
        raise Exception('layer3 not found in SVG')

    bones = {}
    def assign(bid, p):
        d = p.attrib.get('d', '').strip()
        if d:
            bones.setdefault(bid, []).append(d)

    for el in layer3:
        eid = el.attrib.get('id', '')
        paths = el.findall('.//{http://www.w3.org/2000/svg}path') if el.tag.endswith('g') else [el]
        
        if eid == 'Skull':
            for c in el:
                cid = c.attrib.get('id', '')
                cpaths = c.findall('.//{http://www.w3.org/2000/svg}path')
                if cid == 'Mandible':
                    for p in cpaths: assign('mandible', p)
                elif cid == 'g1297': # teeth / alveolar maxilla
                    for p in cpaths: assign('facial_bones', p)
                elif cid == 'Cranium':
                    for p in cpaths:
                        d = p.attrib.get('d', '')
                        nums = [float(x) for x in re.findall(r'[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?', d)]
                        ys = nums[1::2]
                        avg_y = sum(ys)/len(ys) if ys else 0
                        # Upper skull calvaria vs facial/nasal/orbit bones
                        if avg_y > 75:
                            assign('facial_bones', p)
                        else:
                            assign('cranium', p)
        elif eid == 'CervicalVertebrae':
            for p in paths: assign('cervical_spine', p)
        elif eid == 'ThoracicVertebrae' or eid in ('g801', 'path639', 'path1115'):
            for p in paths: assign('thoracic_spine', p)
        elif eid == 'LumbarVertebrae' or eid in ('path791', 'path793', 'path797', 'path799'):
            for p in paths: assign('lumbar_spine', p)
        elif eid in ('Sacrum', 'Coccyx'):
            for p in paths: assign('sacrum_coccyx', p)
        elif eid == 'ClavicleRight':
            for p in paths: assign('clavicle_r', p)
        elif eid == 'ClavicleLeft':
            for p in paths: assign('clavicle_l', p)
        elif eid in ('Manubrium', 'Sternum') or eid in ('g1609', 'path1607'):
            for p in paths: assign('sternum', p)
        elif eid == 'Scapula':
            for p in paths:
                d = p.attrib.get('d', '')
                xs = [float(x) for x in re.findall(r'[-+]?\d*\.?\d+', d)[0::2]]
                if sum(xs)/len(xs) < 203.5:
                    assign('scapula_r', p)
                else:
                    assign('scapula_l', p)
        elif eid == 'g845': # Ribs
            for p in paths:
                d = p.attrib.get('d', '')
                xs = [float(x) for x in re.findall(r'[-+]?\d*\.?\d+', d)[0::2]]
                if sum(xs)/len(xs) < 203.5:
                    assign('ribs_r', p)
                else:
                    assign('ribs_l', p)
        elif eid in ('HumerusRight', 'g1753'):
            for p in paths: assign('humerus_r', p)
        elif eid in ('HumerusLeft', 'path1679', 'path1681', 'path1683', 'path375'):
            for p in paths: assign('humerus_l', p)
        elif eid == 'RadiusRight':
            for p in paths: assign('radius_r', p)
        elif eid == 'UlnaRight':
            for p in paths: assign('ulna_r', p)
        elif eid == 'RadiusLeft':
            for p in paths: assign('radius_l', p)
        elif eid == 'UlnaLeft':
            for p in paths: assign('ulna_l', p)
        elif eid == 'HandRight':
            for sub in el:
                sid = sub.attrib.get('id', '')
                sub_paths = sub.findall('.//{http://www.w3.org/2000/svg}path') if sub.tag.endswith('g') else [sub]
                if sid == 'CarpalsRight':
                    for p in sub_paths: assign('carpals_r', p)
                else:
                    for p in sub_paths: assign('hand_r', p)
        elif eid == 'HandLeft':
            for sub in el:
                sid = sub.attrib.get('id', '')
                sub_paths = sub.findall('.//{http://www.w3.org/2000/svg}path') if sub.tag.endswith('g') else [sub]
                if sid == 'CarpalsLeft':
                    for p in sub_paths: assign('carpals_l', p)
                else:
                    for p in sub_paths: assign('hand_l', p)
        elif eid in ('PelvicGirdle', 'g447'):
            for p in paths:
                d = p.attrib.get('d', '')
                nums = [float(x) for x in re.findall(r'[-+]?\d*\.?\d+', d)[0::2]]
                # path517 is full pelvis ring spanning both sides; assign to pelvis_common or both
                if p.attrib.get('id') == 'path517':
                    assign('pelvis_common', p)
                elif sum(nums)/len(nums) < 203.5:
                    assign('pelvis_r', p)
                else:
                    assign('pelvis_l', p)
        elif eid in ('g3760', 'path481'):
            for p in paths: assign('femur_r', p)
        elif eid in ('FemurLeft', 'path499'):
            for p in paths: assign('femur_l', p)
        elif eid == 'PatellaRight':
            for p in paths: assign('patella_r', p)
        elif eid == 'PatellaLeft':
            for p in paths: assign('patella_l', p)
        elif eid in ('TibiaRight', 'path479'):
            for p in paths: assign('tibia_r', p)
        elif eid in ('TibiaLeft', 'path513'):
            for p in paths: assign('tibia_l', p)
        elif eid == 'FibulaRight':
            for p in paths: assign('fibula_r', p)
        elif eid == 'FibulaLeft':
            for p in paths: assign('fibula_l', p)
        elif eid == 'FootRight':
            for sub in el:
                sid = sub.attrib.get('id', '')
                sub_paths = sub.findall('.//{http://www.w3.org/2000/svg}path') if sub.tag.endswith('g') else [sub]
                if sid == 'TarsalsRight':
                    for p in sub_paths: assign('tarsals_r', p)
                else:
                    for p in sub_paths: assign('foot_r', p)
        elif eid == 'FootLeft':
            for sub in el:
                sid = sub.attrib.get('id', '')
                sub_paths = sub.findall('.//{http://www.w3.org/2000/svg}path') if sub.tag.endswith('g') else [sub]
                if sid == 'TarsalsLeft':
                    for p in sub_paths: assign('tarsals_l', p)
                else:
                    for p in sub_paths: assign('foot_l', p)
        elif eid.startswith('path38') or eid.startswith('path39') or eid.startswith('path40') or eid.startswith('path41'):
            for p in paths: assign('sternum', p)

    def round_coords(d):
        def repl(m):
            val = float(m.group(0))
            if val.is_integer():
                return str(int(val))
            return f'{val:.2f}'.rstrip('0').rstrip('.')
        return re.sub(r'[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?', repl, d)

    # Compute bounding boxes and centers
    bboxes = {}
    centroids = {}
    for bid, dlist in bones.items():
        all_d = ' '.join(dlist)
        nums = [float(x) for x in re.findall(r'[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?', all_d)]
        xs = nums[0::2]
        ys = nums[1::2]
        if xs and ys:
            min_x, max_x = min(xs), max(xs)
            min_y, max_y = min(ys), max(ys)
            bboxes[bid] = (min_x, min_y, max_x, max_y)
            centroids[bid] = (sum(xs)/len(xs), sum(ys)/len(ys))

    # Add joints coordinates
    joints = {
        'joint_shoulder_r': (116.0, 168.0),
        'joint_shoulder_l': (290.0, 168.0),
        'joint_elbow_r': (85.0, 308.0),
        'joint_elbow_l': (322.0, 308.0),
        'joint_wrist_r': (78.0, 416.0),
        'joint_wrist_l': (332.0, 416.0),
        'joint_hip_r': (160.0, 385.0),
        'joint_hip_l': (247.0, 385.0),
        'joint_knee_r': (172.0, 592.0),
        'joint_knee_l': (228.0, 592.0),
        'joint_ankle_r': (168.0, 764.0),
        'joint_ankle_l': (234.0, 764.0),
    }

    # Generate Dart file
    out_file = 'lib/clinical/skeleton_data.dart'
    with open(out_file, 'w', encoding='utf-8') as f:
        f.write('// GENERATED ANATOMICAL HUMAN SKELETON VECTOR DATA\n')
        f.write('// Based on Wikimedia Commons Medical Anatomical Diagram (Public Domain)\n')
        f.write('// ViewBox: 0 0 435.687 841.890\n')
        f.write('// Midline x: 203.5 (Anterior View: Patient Right is x < 203.5, Patient Left is x > 203.5)\n\n')
        f.write("import 'dart:ui';\n\n")
        f.write('class SkeletonAnatomicalData {\n')
        f.write('  SkeletonAnatomicalData._();\n\n')
        f.write('  static const double viewBoxWidth = 435.687;\n')
        f.write('  static const double viewBoxHeight = 841.890;\n')
        f.write('  static const double midlineX = 203.5;\n\n')

        # Joint coordinates
        f.write('  /// Anatomical joint center coordinates (x, y)\n')
        f.write('  static const jointCoordinates = <String, Offset>{\n')
        for jid, (jx, jy) in joints.items():
            f.write(f"    '{jid}': Offset({jx:.1f}, {jy:.1f}),\n")
        f.write('  };\n\n')

        # Bounding boxes
        f.write('  /// Bounding boxes for bones in viewBox space (l, t, w, h)\n')
        f.write('  static const boneBoundingBoxes = <String, Rect>{\n')
        for bid, (min_x, min_y, max_x, max_y) in sorted(bboxes.items()):
            w = max_x - min_x
            h = max_y - min_y
            f.write(f"    '{bid}': Rect.fromLTWH({min_x:.2f}, {min_y:.2f}, {w:.2f}, {h:.2f}),\n")
        f.write('  };\n\n')

        # Centroids
        f.write('  /// Anatomical center coordinates for badge placement\n')
        f.write('  static const boneCentroids = <String, Offset>{\n')
        for bid, (cx, cy) in sorted(centroids.items()):
            f.write(f"    '{bid}': Offset({cx:.2f}, {cy:.2f}),\n")
        f.write('  };\n\n')

        # Raw SVG Path Data map
        f.write('  /// Raw SVG path definitions per bone ID\n')
        f.write('  static const rawSvgPaths = <String, String>{\n')
        for bid, dlist in sorted(bones.items()):
            combined = ' '.join(dlist)
            rounded = round_coords(combined)
            # Escape quotes if any
            clean_d = rounded.replace("'", "\\'")
            f.write(f"    '{bid}': '{clean_d}',\n")
        f.write('  };\n')
        f.write('}\n')

    print(f'Successfully generated {out_file} ({os.path.getsize(out_file)} bytes)')

if __name__ == '__main__':
    build()
