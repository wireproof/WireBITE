import Foundation
let supported = ["SK-LunchBox", "SK-LunchBox-01", "SK-LunchBox-42", "sk_lunch box_03", "SK LunchBox2"]
let possible = ["Akhia Lunch Box", "Lunch-Box 8", "保温饭盒", "電熱飯盒", "Bento Box", "Heated Bento", "MealBox", "Lunch Warmer"]
let excluded = ["SK-Socks-03","Stockings","SK-FoodWarmingTray","SK-HeatingPail","SK-Mat-03","SK-LightBulb","SK-Ankle","SK-PetPad","SK-Jacket","SK-Hoodie","SK-Hat","SK-Belt","SK-Vest","SK-Pad","SK-Knee","SK-PetBed","SK-CoopDoor","SK-LiveLigh","SK-BedLigh","SK-LunchBox-Socks","Lunchbox Speaker","HeatingBox","Bento","Akhia","", "SK-LunchBoxer"]
for n in supported { precondition(LunchboxIdentity(advertised:n)?.family == .syncker, n) }
for n in possible { precondition(LunchboxIdentity(advertised:n)?.family == .possible, n) }
for n in excluded { precondition(LunchboxIdentity(advertised:n) == nil, n) }
precondition(LunchboxIdentity(advertised:nil) == nil)
precondition(LunchboxIdentity(advertised:" ",cached:"SK-LunchBox-01")?.suffix == "01")
precondition(LunchboxIdentity(advertised:"SK-Socks",cached:"SK-LunchBox") == nil)
print(supported.count + possible.count + excluded.count + 3, "discovery checks passed")

let resumeID = UUID()
precondition(LunchboxIdentity.shouldResume(resumeID,resumeID,verified:true))
precondition(!LunchboxIdentity.shouldResume(nil,resumeID,verified:true))
precondition(!LunchboxIdentity.shouldResume(resumeID,UUID(),verified:true))
precondition(!LunchboxIdentity.shouldResume(resumeID,resumeID,verified:false))
