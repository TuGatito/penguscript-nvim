" Sintaxis de PenguScript 0.2 para Neovim.
"
" Regla de oro: este archivo solo enlaza a grupos estándar (Comment, Keyword,
" Type, Function, String...).  No define colores, de modo que funciona con
" cualquier tema y con los semantic tokens del LSP.

if exists("b:current_syntax")
  finish
endif

syn case match
syn sync minlines=50

" Comentarios -----------------------------------------------------------------
syn keyword penguTodo contained TODO FIXME XXX NOTE HACK BUG

" Strings, chars e interpolación ----------------------------------------------
syn region penguString start=/"/ skip=/\\"/ end=/"/ contains=penguEscape,penguInterpolation,@Spell
syn region penguStringInterp start=/"/ skip=/\\"/ end=/"/ contained contains=penguEscape,@Spell
syn region penguInterpolation start=/#{/ end=/[}]/ contained contains=@penguInterp
syn cluster penguInterp contains=penguKeyword,penguConditional,penguRepeat,penguStatement,penguStorage,penguStructure,penguTypedef,penguBoolean,penguConstant,penguType,penguTypeName,penguNamespace,penguVariant,penguNumber,penguOperator,penguFunctionCall,penguSelf,penguField,penguDot,penguStringInterp
syn match penguEscape /\\[nrt0abfv"'#\\]/ contained
syn match penguEscape /\\x[0-9A-Fa-f]\{2\}/ contained
syn match penguEscape /\\u{[0-9A-Fa-f]\+}/ contained
syn match penguCharacter /'\%([^'\\]\|\\\\.\)'/ contains=penguEscape

" Números ---------------------------------------------------------------------
syn match penguNumber /\<0[xX][0-9A-Fa-f_]\+\>/
syn match penguNumber /\<0[bB][01_]\+\>/
syn match penguNumber /\<0[oO][0-7_]\+\>/
syn match penguFloat /\<\d[0-9_]*\.\d[0-9_]*\%([eE][+-]\?\d[0-9_]*\)\?\>/
syn match penguFloat /\<\d[0-9_]*[eE][+-]\?\d[0-9_]*\>/
syn match penguNumber /\<\d[0-9_]*\>/

" Nombres y llamadas ----------------------------------------------------------
syn match penguFunction /^\s*\zs[A-Za-z_][A-Za-z0-9_]*\ze\s*=\s*(/
syn match penguFunction /^\s*\zs[A-Za-z_][A-Za-z0-9_]*\ze\s*=\s*->/
syn match penguFunction /^\s*\%(mut\|static\|async\|unsafe\)\s\+\zs[A-Za-z_][A-Za-z0-9_]*\ze\s*=\s*(/
syn match penguFunctionCall /\<\zs[a-z_][A-Za-z0-9_]*\ze\s*(/
syn match penguField /^\s*\zs[A-Za-z_][A-Za-z0-9_]*\ze\s*:/
syn match penguField /@\zs[A-Za-z_][A-Za-z0-9_]*\>/
syn match penguTypeName /\<\zs[A-Z][A-Za-z0-9_]*\ze\>/
syn match penguNamespace /\<\zs[a-z_][A-Za-z0-9_]*\ze::/
syn match penguSelf /@/

" Declaraciones y tipos -------------------------------------------------------
syn keyword penguStructure realm rune omen flags enchanting glyph inscribe mirror heir meld host callback opaque
syn keyword penguTypedef echo seal
syn keyword penguInclude invoke from as
syn keyword penguPreProc declare extern link define
syn keyword penguStorage mut const static unsafe async await needs private operator
syn keyword penguKeyword constructor destructor parent bits
syn keyword penguConditional if then else unless when switch match
syn keyword penguRepeat while until repeat for in break continue
syn keyword penguStatement do defer return pass
syn keyword penguBoolean true false
syn keyword penguConstant none nullptr

" Tipos primitivos y de la biblioteca estándar ---------------------------------
syn keyword penguType void bool char signed unsigned short int long float double wchar_t char8_t char16_t char32_t nullptr_t
syn keyword penguType int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t size_t ptrdiff_t intptr_t uintptr_t byte
syn keyword penguType string wstring u8string u16string u32string string_view wstring_view u8string_view u16string_view u32string_view
syn keyword penguType vector array deque list forward_list set multiset unordered_set unordered_multiset
syn keyword penguType map multimap unordered_map unordered_multimap stack queue priority_queue span pair tuple bitset
syn keyword penguType unique shared weak ref raw optional variant any function future
syn keyword penguType Ordering thread Channel ThreadPool Task mutex shared_mutex condition_variable atomic complex init_list
syn keyword penguType int64 bigint number

" Operadores y puntuación -----------------------------------------------------
syn match penguDot /\./
syn match penguDelimiter /[()\[\]{}]/
syn match penguSeparator /[,:]/
syn keyword penguOperator and or not
syn match penguOperator /<=>\|\.\.\.\|<<=\|>>=\|\.\.<\|->\|::\|==\|!=\|<=\|>=\|+=\|-=\|\*=\|\/=\|%=\|&=\||=\|\^=\|<<\|>>\|\.\.\|[=+\-*\/%&|^~!<>?]/
syn match penguOperator /#\%({\)\@!/
syn match penguVariant /\%(::\)\@<=[A-Z][A-Za-z0-9_]*\>/

syn match penguPipe /^\s*\zs\<pipe\>\ze\s\+\%([a-z_][A-Za-z0-9_]*::\)*[A-Za-z_][A-Za-z0-9_]*/
" El comentario se define al final para que `--` gane al operador `-`.
syn match penguComment /--.*$/ contains=penguTodo,@Spell

" Enlaces a grupos estándar ---------------------------------------------------
hi def link penguComment Comment
hi def link penguTodo Todo
hi def link penguString String
hi def link penguStringInterp String
hi def link penguEscape SpecialChar
hi def link penguInterpolation Special
hi def link penguCharacter Character
hi def link penguNumber Number
hi def link penguFloat Number
hi def link penguFunction Function
hi def link penguFunctionCall Function
hi def link penguField Identifier
hi def link penguTypeName Type
hi def link penguNamespace Include
hi def link penguVariant Constant
hi def link penguSelf Special
hi def link penguStructure Structure
hi def link penguTypedef Typedef
hi def link penguInclude Include
hi def link penguPreProc PreProc
hi def link penguStorage StorageClass
hi def link penguKeyword Keyword
hi def link penguConditional Conditional
hi def link penguRepeat Repeat
hi def link penguStatement Statement
hi def link penguBoolean Boolean
hi def link penguConstant Constant
hi def link penguType Type
hi def link penguOperator Operator
hi def link penguPipe Statement
hi def link penguDot Delimiter
hi def link penguDelimiter Delimiter
hi def link penguSeparator Delimiter

let b:current_syntax = "pengu"
