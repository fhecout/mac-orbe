const { ui, storage } = orbe;
const GOAL = 8;

// Local date, so the counter restarts at midnight.
const today = () => {
  const now = new Date();
  return `${now.getFullYear()}-${now.getMonth() + 1}-${now.getDate()}`;
};

const glasses = () => {
  const saved = storage.get("day");
  return saved && saved.date === today() ? saved.count : 0;
};

orbe.on("change", (delta) => {
  storage.set("day", { date: today(), count: Math.max(0, glasses() + delta) });
});

orbe.on("reset", () => {
  storage.set("day", { date: today(), count: 0 });
});

// An empty handler is enough: the widget is drawn again after every event.
orbe.on("refresh", () => {});

orbe.render(({ size }) => {
  const count = glasses();
  const done = count >= GOAL;
  const color = done ? "green" : "blue";
  const ring = ui.ring(count / GOAL, { text: `${count}/${GOAL}`, color });
  const buttons = ui.row([
    ui.button("Remover um copo", "change", { value: -1, symbol: "minus", style: "icon", color: 'red' }),
    ui.button("Adicionar um copo", "change", { value: 1, symbol: "plus", style: "icon", color }),
    ui.button("Resetar", "reset", { symbol: "arrow.counterclockwise", style: "icon", color: 'purple' }),
  ]);

  if (size === "small") return ui.column([ring, buttons]);
  return ui.row([
    ring,
    ui.column([
      ui.text("Água", { style: "title" }),
      ui.text(done ? "Meta batida!" : `Faltam ${GOAL - count}`, { style: "caption", color: "secondary" }),
      buttons,
    ], { align: "start" }),
  ], { spacing: 12 });
});
