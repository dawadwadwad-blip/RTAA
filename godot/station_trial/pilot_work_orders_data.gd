extends RefCounted
## Generated from data/pilot_work_orders.json.

const DISTRICTS := {
	"Church Hill": {
		"wish": "Keep the porches, character and views.",
		"fear": "A beautiful street that its neighbors cannot afford.",
		"reviewers": [
			"character",
			"affordable"
		],
		"choices": {
			"porch_care": {
				"title": "Care for the existing porch",
				"benefit": "Repair the shared porch notice and trim.",
				"cost": "A repair leaves the wider affordability problem for the next plan.",
				"receipt": "PORCH CARE RECORDED",
				"return_responses": {
					"character": "Mae · The porch is still here. The next plan still has to keep its neighbors able to stay.",
					"affordable": "Ellis · Trimmed porch or not, rent is not the repair. The remaining cost is who can afford to stay."
				}
			},
			"clear_forecourt": {
				"title": "Keep the forecourt accessible",
				"benefit": "Mark the shared approach and post a clear-access notice.",
				"cost": "Keeping access clear limits how the forecourt can be used.",
				"receipt": "SHARED APPROACH CLEAR",
				"return_responses": {
					"character": "Mae · Clear access keeps the porch usable. A clear way is not an empty lot.",
					"affordable": "Ellis · Nothing is displaced. The remaining cost is that the clear way cannot become room for anything else."
				}
			}
		},
		"prerequisite": {
			"kind": "first_delivery",
			"message": "Finish the first delivery, hear both neighbors and debrief Birdie."
		}
	},
	"Shockoe Bottom": {
		"wish": "Keep local shops supplied and the street alive.",
		"fear": "Another plan that shifts the burden onto people already here.",
		"reviewers": [
			"delivery",
			"walking"
		],
		"choices": {
			"delivery_plan": {
				"title": "Post a delivery plan",
				"benefit": "Record where deliveries go under the current bay decision.",
				"cost": "A closed bay still sends unloading to another curb.",
				"receipt": "DELIVERY PLAN POSTED",
				"return_responses": {
					"delivery": "Inez · The notice is posted. With this bay decision my crews still unload wherever the curb allows.",
					"walking": "Owen · Shops stay supplied. The remaining cost lands on people carrying goods and stepping around."
				}
			},
			"walking_access": {
				"title": "Protect walking access",
				"benefit": "Post a clear-walkway notice beside the bay.",
				"cost": "Delivery crews still have to carry goods to the shops.",
				"receipt": "WALKING ACCESS POSTED",
				"return_responses": {
					"delivery": "Inez · Clear walkway helps walkers. The remaining cost is my crews still carrying goods to every shop.",
					"walking": "Owen · Walking is protected. The remaining cost is on the delivery crews, not the street."
				}
			}
		},
		"prerequisite": {
			"kind": "franklin_hearing",
			"message": "Hear Inez and Owen, mark the bay and file the hearing."
		}
	}
}
