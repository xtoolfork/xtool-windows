// ProductType (AppleDB), body in mm, display in pixels and pixels/inch (Apple specs).
// Corner radii and cutout widths are visual estimates in logical points.
type Frame = [name: string, width: number, height: number, pixels: number, lines: number,
  ppi: number, radius: number, cutout: "wide" | "notch" | "island" | "compact" | "home"];

export const frames: Record<string, Frame> = {
  "iPhone12,1": ["11",75.7,150.9,828,1792,326,41,"wide"],
  "iPhone12,3": ["11 Pro",71.4,144,1125,2436,458,39,"wide"],
  "iPhone12,5": ["11 Pro Max",77.8,158,1242,2688,458,39,"wide"],
  "iPhone12,8": ["SE (2nd gen)",67.3,138.4,750,1334,326,0,"home"],
  "iPhone13,1": ["12 mini",64.2,131.5,1080,2340,476,44,"wide"],
  "iPhone13,2": ["12",71.5,146.7,1170,2532,460,47,"wide"],
  "iPhone13,3": ["12 Pro",71.5,146.7,1170,2532,460,47,"wide"],
  "iPhone13,4": ["12 Pro Max",78.1,160.8,1284,2778,458,47,"wide"],
  "iPhone14,2": ["13 Pro",71.5,146.7,1170,2532,460,47,"notch"],
  "iPhone14,3": ["13 Pro Max",78.1,160.8,1284,2778,458,47,"notch"],
  "iPhone14,4": ["13 mini",64.2,131.5,1080,2340,476,44,"notch"],
  "iPhone14,5": ["13",71.5,146.7,1170,2532,460,47,"notch"],
  "iPhone14,6": ["SE (3rd gen)",67.3,138.4,750,1334,326,0,"home"],
  "iPhone14,7": ["14",71.5,146.7,1170,2532,460,47,"notch"],
  "iPhone14,8": ["14 Plus",78.1,160.8,1284,2778,458,47,"notch"],
  "iPhone15,2": ["14 Pro",71.5,147.5,1179,2556,460,55,"island"],
  "iPhone15,3": ["14 Pro Max",77.6,160.7,1290,2796,460,55,"island"],
  "iPhone15,4": ["15",71.6,147.6,1179,2556,460,55,"island"],
  "iPhone15,5": ["15 Plus",77.8,160.9,1290,2796,460,55,"island"],
  "iPhone16,1": ["15 Pro",70.6,146.6,1179,2556,460,55,"island"],
  "iPhone16,2": ["15 Pro Max",76.7,159.9,1290,2796,460,55,"island"],
  "iPhone17,1": ["16 Pro",71.5,149.6,1206,2622,460,62,"island"],
  "iPhone17,2": ["16 Pro Max",77.6,163,1320,2868,460,62,"island"],
  "iPhone17,3": ["16",71.6,147.6,1179,2556,460,55,"island"],
  "iPhone17,4": ["16 Plus",77.8,160.9,1290,2796,460,55,"island"],
  "iPhone17,5": ["16e",71.5,146.7,1170,2532,460,47,"notch"],
  "iPhone18,1": ["17 Pro",71.9,150,1206,2622,460,62,"island"],
  "iPhone18,2": ["17 Pro Max",78,163.4,1320,2868,460,62,"island"],
  "iPhone18,3": ["17",71.5,149.6,1206,2622,460,62,"island"],
  "iPhone18,4": ["Air",76.2,156.2,1260,2736,460,62,"island"],
  "iPhone18,5": ["17e",71.5,146.7,1170,2532,460,47,"notch"],
  "iPhone19,2": ["18 Pro",71.9,150,1206,2622,460,62,"compact"],
  "iPhone19,3": ["18 Pro Max",78,163.4,1320,2868,460,62,"compact"]
};
frames["iPhone19,7"] = frames["iPhone19,3"];
