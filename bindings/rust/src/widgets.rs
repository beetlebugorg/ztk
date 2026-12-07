//! The widget types. Written by tools/api-gen.zig from src/api/: do not edit.
//! SPDX-License-Identifier: BSD-2-Clause
use crate::{A11y, Command, Result, Ui, Var, Widget, Words};

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Side {
    Top,
    Bottom,
    Left,
    Right,
}

impl Side {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Side::Top => "top",
            Side::Bottom => "bottom",
            Side::Left => "left",
            Side::Right => "right",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Fill {
    None,
    X,
    Y,
    Both,
}

impl Fill {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Fill::None => "none",
            Fill::X => "x",
            Fill::Y => "y",
            Fill::Both => "both",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Anchor {
    N,
    Ne,
    E,
    Se,
    S,
    Sw,
    W,
    Nw,
    Center,
}

impl Anchor {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Anchor::N => "n",
            Anchor::Ne => "ne",
            Anchor::E => "e",
            Anchor::Se => "se",
            Anchor::S => "s",
            Anchor::Sw => "sw",
            Anchor::W => "w",
            Anchor::Nw => "nw",
            Anchor::Center => "center",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Relief {
    Flat,
    Raised,
    Sunken,
    Groove,
    Ridge,
    Solid,
}

impl Relief {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Relief::Flat => "flat",
            Relief::Raised => "raised",
            Relief::Sunken => "sunken",
            Relief::Groove => "groove",
            Relief::Ridge => "ridge",
            Relief::Solid => "solid",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum State {
    Normal,
    Active,
    Disabled,
}

impl State {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            State::Normal => "normal",
            State::Active => "active",
            State::Disabled => "disabled",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EntryState {
    Normal,
    Disabled,
    Readonly,
}

impl EntryState {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            EntryState::Normal => "normal",
            EntryState::Disabled => "disabled",
            EntryState::Readonly => "readonly",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Justify {
    Left,
    Center,
    Right,
}

impl Justify {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Justify::Left => "left",
            Justify::Center => "center",
            Justify::Right => "right",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Orient {
    Horizontal,
    Vertical,
}

impl Orient {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Orient::Horizontal => "horizontal",
            Orient::Vertical => "vertical",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EditState {
    Normal,
    Disabled,
}

impl EditState {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            EditState::Normal => "normal",
            EditState::Disabled => "disabled",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SelectMode {
    Browse,
    Single,
    Multiple,
    Extended,
}

impl SelectMode {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            SelectMode::Browse => "browse",
            SelectMode::Single => "single",
            SelectMode::Multiple => "multiple",
            SelectMode::Extended => "extended",
        }
    }
}

/// A value of the option of the same name.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Wrap {
    None,
    Char,
    Word,
}

impl Wrap {
    /// The Tk word of the value.
    pub fn word(self) -> &'static str {
        match self {
            Wrap::None => "none",
            Wrap::Char => "char",
            Wrap::Word => "word",
        }
    }
}

/// The options of a frame. A `None` field keeps its value.
#[derive(Default)]
pub struct FrameOptions {
    pub width: Option<i32>,
    pub height: Option<i32>,
    pub relief: Option<Relief>,
    pub borderwidth: Option<i32>,
    pub background: Option<String>,
    pub a11y: A11y,
}

/// A frame. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Frame {
    pub w: Widget,
}

impl Ui {
    /// Makes a frame in `parent`.
    pub fn frame(&self, parent: &Widget, o: FrameOptions) -> Result<Frame> {
        let x = Frame { w: self.make("frame", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Frame {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: FrameOptions) -> Result<()> {
        let mut words = Words::default();
        words.int("-width", o.width);
        words.int("-height", o.height);
        words.word("-relief", o.relief.map(|v| v.word()));
        words.int("-borderwidth", o.borderwidth);
        words.str("-background", &o.background);
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a label. A `None` field keeps its value.
#[derive(Default)]
pub struct LabelOptions {
    pub text: Option<String>,
    pub anchor: Option<Anchor>,
    pub wraplength: Option<i32>,
    pub foreground: Option<String>,
    pub background: Option<String>,
    pub a11y: A11y,
}

/// A label. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Label {
    pub w: Widget,
}

impl Ui {
    /// Makes a label in `parent`.
    pub fn label(&self, parent: &Widget, o: LabelOptions) -> Result<Label> {
        let x = Label { w: self.make("label", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Label {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: LabelOptions) -> Result<()> {
        let mut words = Words::default();
        words.str("-text", &o.text);
        words.word("-anchor", o.anchor.map(|v| v.word()));
        words.int("-wraplength", o.wraplength);
        words.str("-foreground", &o.foreground);
        words.str("-background", &o.background);
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a button. A `None` field keeps its value.
#[derive(Default)]
pub struct ButtonOptions {
    pub text: Option<String>,
    pub command: Option<Command>,
    pub state: Option<State>,
    pub width: Option<i32>,
    pub anchor: Option<Anchor>,
    pub a11y: A11y,
}

/// A button. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Button {
    pub w: Widget,
}

impl Ui {
    /// Makes a button in `parent`.
    pub fn button(&self, parent: &Widget, o: ButtonOptions) -> Result<Button> {
        let x = Button { w: self.make("button", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Button {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: ButtonOptions) -> Result<()> {
        let mut words = Words::default();
        words.str("-text", &o.text);
        if let Some(f) = o.command {
            let name = self.w.command(f);
            words.0.push("-command".into());
            words.0.push(name);
        }
        words.word("-state", o.state.map(|v| v.word()));
        words.int("-width", o.width);
        words.word("-anchor", o.anchor.map(|v| v.word()));
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a entry. A `None` field keeps its value.
#[derive(Default)]
pub struct EntryOptions {
    pub width: Option<i32>,
    pub show: Option<String>,
    pub state: Option<EntryState>,
    pub justify: Option<Justify>,
    pub textvariable: Option<Var<String>>,
    pub a11y: A11y,
}

/// A entry. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Entry {
    pub w: Widget,
}

impl Ui {
    /// Makes a entry in `parent`.
    pub fn entry(&self, parent: &Widget, o: EntryOptions) -> Result<Entry> {
        let x = Entry { w: self.make("entry", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Entry {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: EntryOptions) -> Result<()> {
        let mut words = Words::default();
        words.int("-width", o.width);
        words.str("-show", &o.show);
        words.word("-state", o.state.map(|v| v.word()));
        words.word("-justify", o.justify.map(|v| v.word()));
        if let Some(v) = &o.textvariable {
            words.0.push("-textvariable".into());
            words.0.push(v.name.clone());
        }
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a checkbutton. A `None` field keeps its value.
#[derive(Default)]
pub struct CheckbuttonOptions {
    pub text: Option<String>,
    pub command: Option<Command>,
    pub state: Option<State>,
    pub variable: Option<Var<bool>>,
    pub a11y: A11y,
}

/// A checkbutton. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Checkbutton {
    pub w: Widget,
}

impl Ui {
    /// Makes a checkbutton in `parent`.
    pub fn checkbutton(&self, parent: &Widget, o: CheckbuttonOptions) -> Result<Checkbutton> {
        let x = Checkbutton { w: self.make("checkbutton", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Checkbutton {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: CheckbuttonOptions) -> Result<()> {
        let mut words = Words::default();
        words.str("-text", &o.text);
        if let Some(f) = o.command {
            let name = self.w.command(f);
            words.0.push("-command".into());
            words.0.push(name);
        }
        words.word("-state", o.state.map(|v| v.word()));
        if let Some(v) = &o.variable {
            words.0.push("-variable".into());
            words.0.push(v.name.clone());
        }
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a radiobutton. A `None` field keeps its value.
#[derive(Default)]
pub struct RadiobuttonOptions {
    pub text: Option<String>,
    pub value: Option<String>,
    pub variable: Option<Var<String>>,
    pub command: Option<Command>,
    pub state: Option<State>,
    pub a11y: A11y,
}

/// A radiobutton. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Radiobutton {
    pub w: Widget,
}

impl Ui {
    /// Makes a radiobutton in `parent`.
    pub fn radiobutton(&self, parent: &Widget, o: RadiobuttonOptions) -> Result<Radiobutton> {
        let x = Radiobutton { w: self.make("radiobutton", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Radiobutton {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: RadiobuttonOptions) -> Result<()> {
        let mut words = Words::default();
        words.str("-text", &o.text);
        words.str("-value", &o.value);
        if let Some(v) = &o.variable {
            words.0.push("-variable".into());
            words.0.push(v.name.clone());
        }
        if let Some(f) = o.command {
            let name = self.w.command(f);
            words.0.push("-command".into());
            words.0.push(name);
        }
        words.word("-state", o.state.map(|v| v.word()));
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a scale. A `None` field keeps its value.
#[derive(Default)]
pub struct ScaleOptions {
    pub from: Option<f64>,
    pub to: Option<f64>,
    pub resolution: Option<f64>,
    pub orient: Option<Orient>,
    pub length: Option<i32>,
    pub showvalue: Option<bool>,
    pub label: Option<String>,
    pub variable: Option<Var<f64>>,
    pub command: Option<Command>,
    pub state: Option<State>,
    pub a11y: A11y,
}

/// A scale. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Scale {
    pub w: Widget,
}

impl Ui {
    /// Makes a scale in `parent`.
    pub fn scale(&self, parent: &Widget, o: ScaleOptions) -> Result<Scale> {
        let x = Scale { w: self.make("scale", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Scale {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: ScaleOptions) -> Result<()> {
        let mut words = Words::default();
        words.float("-from", o.from);
        words.float("-to", o.to);
        words.float("-resolution", o.resolution);
        words.word("-orient", o.orient.map(|v| v.word()));
        words.int("-length", o.length);
        words.bool("-showvalue", o.showvalue);
        words.str("-label", &o.label);
        if let Some(v) = &o.variable {
            words.0.push("-variable".into());
            words.0.push(v.name.clone());
        }
        if let Some(f) = o.command {
            let name = self.w.command(f);
            words.0.push("-command".into());
            words.0.push(name);
        }
        words.word("-state", o.state.map(|v| v.word()));
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a spinbox. A `None` field keeps its value.
#[derive(Default)]
pub struct SpinboxOptions {
    pub from: Option<f64>,
    pub to: Option<f64>,
    pub increment: Option<f64>,
    pub wrap: Option<bool>,
    pub width: Option<i32>,
    pub state: Option<EntryState>,
    pub justify: Option<Justify>,
    pub textvariable: Option<Var<String>>,
    pub command: Option<Command>,
    pub a11y: A11y,
}

/// A spinbox. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Spinbox {
    pub w: Widget,
}

impl Ui {
    /// Makes a spinbox in `parent`.
    pub fn spinbox(&self, parent: &Widget, o: SpinboxOptions) -> Result<Spinbox> {
        let x = Spinbox { w: self.make("spinbox", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Spinbox {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: SpinboxOptions) -> Result<()> {
        let mut words = Words::default();
        words.float("-from", o.from);
        words.float("-to", o.to);
        words.float("-increment", o.increment);
        words.bool("-wrap", o.wrap);
        words.int("-width", o.width);
        words.word("-state", o.state.map(|v| v.word()));
        words.word("-justify", o.justify.map(|v| v.word()));
        if let Some(v) = &o.textvariable {
            words.0.push("-textvariable".into());
            words.0.push(v.name.clone());
        }
        if let Some(f) = o.command {
            let name = self.w.command(f);
            words.0.push("-command".into());
            words.0.push(name);
        }
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a listbox. A `None` field keeps its value.
#[derive(Default)]
pub struct ListboxOptions {
    pub height: Option<i32>,
    pub width: Option<i32>,
    pub selectmode: Option<SelectMode>,
    pub state: Option<EditState>,
    pub a11y: A11y,
}

/// A listbox. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Listbox {
    pub w: Widget,
}

impl Ui {
    /// Makes a listbox in `parent`.
    pub fn listbox(&self, parent: &Widget, o: ListboxOptions) -> Result<Listbox> {
        let x = Listbox { w: self.make("listbox", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Listbox {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: ListboxOptions) -> Result<()> {
        let mut words = Words::default();
        words.int("-height", o.height);
        words.int("-width", o.width);
        words.word("-selectmode", o.selectmode.map(|v| v.word()));
        words.word("-state", o.state.map(|v| v.word()));
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a text. A `None` field keeps its value.
#[derive(Default)]
pub struct TextOptions {
    pub width: Option<i32>,
    pub height: Option<i32>,
    pub wrap: Option<Wrap>,
    pub state: Option<EditState>,
    pub undo: Option<bool>,
    pub a11y: A11y,
}

/// A text. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Text {
    pub w: Widget,
}

impl Ui {
    /// Makes a text in `parent`.
    pub fn text(&self, parent: &Widget, o: TextOptions) -> Result<Text> {
        let x = Text { w: self.make("text", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Text {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: TextOptions) -> Result<()> {
        let mut words = Words::default();
        words.int("-width", o.width);
        words.int("-height", o.height);
        words.word("-wrap", o.wrap.map(|v| v.word()));
        words.word("-state", o.state.map(|v| v.word()));
        words.bool("-undo", o.undo);
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a notebook. A `None` field keeps its value.
#[derive(Default)]
pub struct NotebookOptions {
    pub width: Option<i32>,
    pub height: Option<i32>,
    pub a11y: A11y,
}

/// A notebook. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Notebook {
    pub w: Widget,
}

impl Ui {
    /// Makes a notebook in `parent`.
    pub fn notebook(&self, parent: &Widget, o: NotebookOptions) -> Result<Notebook> {
        let x = Notebook { w: self.make("ttk::notebook", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Notebook {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: NotebookOptions) -> Result<()> {
        let mut words = Words::default();
        words.int("-width", o.width);
        words.int("-height", o.height);
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}

/// The options of a menu. A `None` field keeps its value.
#[derive(Default)]
pub struct MenuOptions {
    pub tearoff: Option<bool>,
    pub a11y: A11y,
}

/// A menu. `w` is its widget.
#[derive(Clone, Debug)]
pub struct Menu {
    pub w: Widget,
}

impl Ui {
    /// Makes a menu in `parent`.
    pub fn menu(&self, parent: &Widget, o: MenuOptions) -> Result<Menu> {
        let x = Menu { w: self.make("menu", parent)? };
        x.set(o)?;
        Ok(x)
    }
}

impl Menu {
    /// Changes the fields of `o` that are not `None`.
    pub fn set(&self, o: MenuOptions) -> Result<()> {
        let mut words = Words::default();
        words.bool("-tearoff", o.tearoff);
        self.w.configure(words)?;
        if o.a11y.name.is_some() || o.a11y.description.is_some() {
            self.w.accessible(&o.a11y)?;
        }
        Ok(())
    }
}
