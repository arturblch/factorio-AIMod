require 'controllers/rules/rule'

-- Queues the hand-craft of a stage whose action is crafting (`craft` of the
-- stage, {recipe=, qty=}) and goes on: the game crafts while the bot walks.
HandCraft = Rule:new{name="hand_craft", kind="step",
  does="queues the hand-craft a stage asks for and goes on while the game crafts"};

function HandCraft:run(context)
  local stage = context.stage;
  if(not (stage and stage.craft) or stage.crafted) then
    return nil;
  end
  stage.crafted = true;
  return {CraftRecipeTask:new{recipe=stage.craft.recipe, qty=stage.craft.qty, background=true}};
end
