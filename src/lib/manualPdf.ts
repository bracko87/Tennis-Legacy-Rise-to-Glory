import type { GameManualDocument, ManualSection } from '../content/manual'

type PdfLine = {
  text: string
  size?: number
  bold?: boolean
  indent?: number
  gapBefore?: number
  gapAfter?: number
}

type PdfPage = PdfLine[]

const PAGE_WIDTH = 595
const PAGE_HEIGHT = 842
const LEFT = 45
const RIGHT = 45
const TOP = 52
const BOTTOM = 48
const CONTENT_WIDTH = PAGE_WIDTH - LEFT - RIGHT

function ascii(input: string) {
  return input
    .replace(/[\u2018\u2019]/g, "'")
    .replace(/[\u201c\u201d]/g, '"')
    .replace(/[\u2013\u2014]/g, '-')
    .replace(/\u2026/g, '...')
    .replace(/\u00d7/g, 'x')
    .replace(/\u2212/g, '-')
    .replace(/\u2264/g, '<=')
    .replace(/\u2265/g, '>=')
    .replace(/\u2192/g, '->')
    .replace(/\u00b7/g, '-')
    .replace(/\u20ac/g, 'EUR ')
    .replace(/[^\x20-\x7E]/g, '')
}

function escapePdfString(input: string) {
  return ascii(input)
    .replace(/\\/g, '\\\\')
    .replace(/\(/g, '\\(')
    .replace(/\)/g, '\\)')
}

function charCapacity(size: number, indent = 0) {
  const available = CONTENT_WIDTH - indent
  return Math.max(24, Math.floor(available / (size * 0.52)))
}

function wrap(text: string, size: number, indent = 0) {
  const clean = text.replace(/\s+/g, ' ').trim()
  const max = charCapacity(size, indent)
  if (!clean) return ['']

  const words = clean.split(' ')
  const lines: string[] = []
  let current = ''

  for (const word of words) {
    const candidate = current ? `${current} ${word}` : word
    if (candidate.length <= max) {
      current = candidate
      continue
    }

    if (current) lines.push(current)

    if (word.length <= max) {
      current = word
    } else {
      let rest = word
      while (rest.length > max) {
        lines.push(rest.slice(0, max))
        rest = rest.slice(max)
      }
      current = rest
    }
  }

  if (current) lines.push(current)
  return lines
}

function addWrapped(target: PdfLine[], text: string, options: Omit<PdfLine, 'text'> = {}) {
  const size = options.size ?? 9
  const indent = options.indent ?? 0
  wrap(text, size, indent).forEach((line, index) => {
    target.push({
      text: line,
      size,
      bold: options.bold,
      indent,
      gapBefore: index === 0 ? options.gapBefore : 0,
      gapAfter: index === wrap(text, size, indent).length - 1 ? options.gapAfter : 0,
    })
  })
}

function sectionLines(section: ManualSection, copy: PdfCopy) {
  const lines: PdfLine[] = []
  addWrapped(lines, section.title, {size:12,bold:true,gapBefore:10,gapAfter:4})

  section.paragraphs?.forEach((paragraph) => {
    addWrapped(lines, paragraph, { size: 9, gapAfter: 4 })
  })

  section.bullets?.forEach((item) => {
    addWrapped(lines, `- ${item}`, { size: 9, indent: 10, gapAfter: 2 })
  })

  section.steps?.forEach((item, index) => {
    addWrapped(lines, `${index + 1}. ${item}`, { size: 9, indent: 10, gapAfter: 2 })
  })

  if (section.table) {
    addWrapped(lines,section.table.headers.join(' | '),{size:7.5,bold:true,gapBefore:5,gapAfter:3})

    section.table.rows.forEach((row) => {
      addWrapped(lines, row.join(' | '), { size: 7.5, indent: 4, gapAfter: 2 })
    })
  }

  if (section.example) {
    addWrapped(lines, `${copy.example}: ${section.example}`, { size: 8.5, indent: 8, gapBefore: 4, gapAfter: 3 })
  }

  if (section.note) {
    addWrapped(lines, `${copy.important}: ${section.note}`, { size: 8.5, bold: true, indent: 8, gapBefore: 4, gapAfter: 3 })
  }

  section.links?.forEach((link) => {
    addWrapped(lines, `${copy.gamePage}: ${link.label} - ${link.href}`, { size: 7.5, indent: 8, gapBefore: 2 })
  })

  return lines
}

type PdfCopy={contents:string;chapter:string;of:string;page:string;version:string;updated:string;example:string;important:string;gamePage:string}
const pdfCopy:Record<string,PdfCopy>={
  "en": {
    "contents": "Contents",
    "chapter": "Chapter",
    "of": "of",
    "page": "Page",
    "version": "Version",
    "updated": "Updated",
    "example": "Example",
    "important": "Important",
    "gamePage": "Game page"
  },
  "de": {
    "contents": "Inhaltsverzeichnis",
    "chapter": "Kapitel",
    "of": "von",
    "page": "Seite",
    "version": "Version",
    "updated": "Aktualisiert",
    "example": "Beispiel",
    "important": "Wichtig",
    "gamePage": "Spielseite"
  },
  "sr": {
    "contents": "Sadržaj",
    "chapter": "Poglavlje",
    "of": "od",
    "page": "Strana",
    "version": "Verzija",
    "updated": "Ažurirano",
    "example": "Primer",
    "important": "Važno",
    "gamePage": "Stranica igre"
  },
  "fr": {
    "contents": "Sommaire",
    "chapter": "Chapitre",
    "of": "sur",
    "page": "Page",
    "version": "Version",
    "updated": "Mis à jour",
    "example": "Exemple",
    "important": "Important",
    "gamePage": "Page du jeu"
  },
  "es": {
    "contents": "Índice",
    "chapter": "Capítulo",
    "of": "de",
    "page": "Página",
    "version": "Versión",
    "updated": "Actualizado",
    "example": "Ejemplo",
    "important": "Importante",
    "gamePage": "Página del juego"
  },
  "it": {
    "contents": "Indice",
    "chapter": "Capitolo",
    "of": "di",
    "page": "Pagina",
    "version": "Versione",
    "updated": "Aggiornato",
    "example": "Esempio",
    "important": "Importante",
    "gamePage": "Pagina di gioco"
  },
  "pt": {
    "contents": "Índice",
    "chapter": "Capítulo",
    "of": "de",
    "page": "Página",
    "version": "Versão",
    "updated": "Atualizado",
    "example": "Exemplo",
    "important": "Importante",
    "gamePage": "Página do jogo"
  },
  "ru": {
    "contents": "Содержание",
    "chapter": "Глава",
    "of": "из",
    "page": "Страница",
    "version": "Версия",
    "updated": "Обновлено",
    "example": "Пример",
    "important": "Важно",
    "gamePage": "Страница игры"
  }
}
function paginate(manual: GameManualDocument) {
  const copy=pdfCopy[manual.meta.locale]??pdfCopy.en
  const pages: PdfPage[] = []

  const titlePage: PdfPage = []
  titlePage.push({ text: 'TENNIS LEGACY: RISE TO GLORY', size: 13, bold: true, gapBefore: 95, gapAfter: 16 })
  addWrapped(titlePage,manual.meta.shortTitle,{size:27,bold:true,gapAfter:16})
  titlePage.push({ text: `${manual.meta.language} - ${copy.version} ${manual.meta.version}`, size: 9, bold: true, gapAfter: 4 })
  titlePage.push({ text: `${copy.updated} ${manual.meta.updated}`, size: 9, gapAfter: 16 })
  addWrapped(titlePage, manual.meta.sourceNotice, { size: 8.5, gapAfter: 10 })
  pages.push(titlePage)

  const toc: PdfPage = [{ text: copy.contents, size: 18, bold: true, gapAfter: 10 }]
  manual.chapters.forEach((chapter, index) => {
    addWrapped(toc, `${String(index + 1).padStart(2, '0')}  ${chapter.title}`, {
      size: 9,
      bold: true,
      gapAfter: 2,
    })
  })
  pages.push(toc)

  manual.chapters.forEach((chapter, chapterIndex) => {
    const chapterLines: PdfLine[] = [
      { text: `${copy.chapter} ${chapterIndex + 1} ${copy.of} ${manual.chapters.length}`, size: 8, bold: true, gapAfter: 5 },
    ]
    addWrapped(chapterLines,chapter.title,{size:19,bold:true,gapAfter:7})
    addWrapped(chapterLines, chapter.summary, { size: 10, gapAfter: 8 })
    chapter.sections.forEach((section) => chapterLines.push(...sectionLines(section,copy)))

    let current: PdfPage = []
    let y = PAGE_HEIGHT - TOP

    const pushPage = () => {
      if (current.length) pages.push(current)
      current = []
      y = PAGE_HEIGHT - TOP
    }

    for (const line of chapterLines) {
      const size = line.size ?? 9
      const lineHeight = size * 1.38
      const needed = (line.gapBefore ?? 0) + lineHeight + (line.gapAfter ?? 0)

      if (y - needed < BOTTOM && current.length) pushPage()

      current.push(line)
      y -= needed
    }

    pushPage()
  })

  return pages
}

function contentStream(lines: PdfLine[], pageNumber: number, pageCount: number) {
  const commands: string[] = []
  let y = PAGE_HEIGHT - TOP

  for (const line of lines) {
    y -= line.gapBefore ?? 0
    const size = line.size ?? 9
    const font = line.bold ? 'F2' : 'F1'
    const x = LEFT + (line.indent ?? 0)
    commands.push(
      `BT /${font} ${size.toFixed(2)} Tf 1 0 0 1 ${x.toFixed(2)} ${y.toFixed(2)} Tm (${escapePdfString(line.text)}) Tj ET`,
    )
    y -= size * 1.38
    y -= line.gapAfter ?? 0
  }

  const footer = `Tennis Legacy Full Game Manual - Page ${pageNumber} of ${pageCount}`
  commands.push(
    `BT /F1 7.00 Tf 1 0 0 1 ${LEFT.toFixed(2)} 24.00 Tm (${escapePdfString(footer)}) Tj ET`,
  )

  return commands.join('\n')
}

function buildPdf(manual: GameManualDocument) {
  const pages = paginate(manual)
  const objects = new Map<number, string>()

  objects.set(1, '<< /Type /Catalog /Pages 2 0 R >>')
  objects.set(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>')
  objects.set(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>')

  const kids: string[] = []

  pages.forEach((lines, index) => {
    const pageId = 5 + index * 2
    const contentId = pageId + 1
    kids.push(`${pageId} 0 R`)

    const stream = contentStream(lines, index + 1, pages.length)
    objects.set(
      pageId,
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${PAGE_WIDTH} ${PAGE_HEIGHT}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${contentId} 0 R >>`,
    )
    objects.set(contentId, `<< /Length ${stream.length} >>\nstream\n${stream}\nendstream`)
  })

  objects.set(2, `<< /Type /Pages /Kids [${kids.join(' ')}] /Count ${pages.length} >>`)

  const maxId = 4 + pages.length * 2
  let pdf = '%PDF-1.4\n% Tennis Legacy Full Game Manual\n'
  const offsets: number[] = new Array(maxId + 1).fill(0)

  for (let id = 1; id <= maxId; id += 1) {
    offsets[id] = pdf.length
    pdf += `${id} 0 obj\n${objects.get(id) ?? '<< >>'}\nendobj\n`
  }

  const xrefOffset = pdf.length
  pdf += `xref\n0 ${maxId + 1}\n`
  pdf += '0000000000 65535 f \n'

  for (let id = 1; id <= maxId; id += 1) {
    pdf += `${String(offsets[id]).padStart(10, '0')} 00000 n \n`
  }

  pdf += `trailer\n<< /Size ${maxId + 1} /Root 1 0 R >>\nstartxref\n${xrefOffset}\n%%EOF\n`

  return new Blob([pdf], { type: 'application/pdf' })
}


/** Browser-rendered pages preserve Unicode, including Cyrillic and diacritics.
 * The existing English text PDF is retained. Localized PDFs use JPEG pages:
 * visually faithful, but their text is not selectable in PDF viewers. */
function buildLocalizedPdf(manual:GameManualDocument) {
  const pages=paginate(manual)
  const copy=pdfCopy[manual.meta.locale]??pdfCopy.en
  const parts:BlobPart[]=[]
  const offsets:number[]=[0]
  const encoder=new TextEncoder()
  let length=0
  function append(text:string|Uint8Array<ArrayBuffer>){
    const bytes=typeof text==='string'?encoder.encode(text):text
    parts.push(bytes as BlobPart);length+=bytes.byteLength
  }
  function object(id:number,body:string,stream?:Uint8Array<ArrayBuffer>){
    offsets[id]=length;append(`${id} 0 obj\n${body}`)
    if(stream){append('\nstream\n');append(stream);append('\nendstream')}
    append('\nendobj\n')
  }
  append('%PDF-1.4\n% Tennis Legacy manual\n')
  object(1,'<< /Type /Catalog /Pages 2 0 R >>')
  object(2,`<< /Type /Pages /Kids [${pages.map((_,i)=>`${3+i*3} 0 R`).join(' ')}] /Count ${pages.length} >>`)
  const canvas=document.createElement('canvas')
  const scale=2
  canvas.width=PAGE_WIDTH*scale;canvas.height=PAGE_HEIGHT*scale
  const ctx=canvas.getContext('2d')
  if(!ctx)throw new Error('PDF canvas unavailable')
  ctx.scale(scale,scale)
  for(const [index,lines] of pages.entries()){
    ctx.fillStyle='#fff';ctx.fillRect(0,0,PAGE_WIDTH,PAGE_HEIGHT)
    ctx.fillStyle='#111';ctx.textBaseline='alphabetic'
    let y=TOP
    for(const line of lines){
      y+=line.gapBefore??0
      const size=line.size??9,x=LEFT+(line.indent??0)
      ctx.font=`${line.bold?'700':'400'} ${size}px Arial, sans-serif`
      ctx.fillText(line.text,x,y,PAGE_WIDTH-RIGHT-x)
      y+=size*1.38+(line.gapAfter??0)
    }
    ctx.font='7px Arial, sans-serif'
    ctx.fillText(`Tennis Legacy · ${copy.page} ${index+1} ${copy.of} ${pages.length}`,LEFT,PAGE_HEIGHT-24,CONTENT_WIDTH)
    const raw=atob(canvas.toDataURL('image/jpeg',0.92).split(',')[1])
    const image=new Uint8Array(new ArrayBuffer(raw.length))
    for(let i=0;i<raw.length;i++)image[i]=raw.charCodeAt(i)
    const pageId=3+index*3,contentId=pageId+1,imageId=pageId+2
    object(pageId,`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${PAGE_WIDTH} ${PAGE_HEIGHT}] /Resources << /XObject << /Im0 ${imageId} 0 R >> >> /Contents ${contentId} 0 R >>`)
    const content=encoder.encode(`q ${PAGE_WIDTH} 0 0 ${PAGE_HEIGHT} 0 0 cm /Im0 Do Q`)
    object(contentId,`<< /Length ${content.length} >>`,content)
    object(imageId,`<< /Type /XObject /Subtype /Image /Width ${canvas.width} /Height ${canvas.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${image.length} >>`,image)
  }
  canvas.width=canvas.height=1
  const xref=length,count=3+pages.length*3
  append(`xref\n0 ${count}\n0000000000 65535 f \n`)
  for(let id=1;id<count;id++)append(`${String(offsets[id]).padStart(10,'0')} 00000 n \n`)
  append(`trailer\n<< /Size ${count} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`)
  return new Blob(parts,{type:'application/pdf'})
}

export function downloadGameManualPdf(manual: GameManualDocument) {
  const blob = manual.meta.locale==='en'?buildPdf(manual):buildLocalizedPdf(manual)
  const url = URL.createObjectURL(blob)
  const anchor = document.createElement('a')
  anchor.href = url
  anchor.download = `Tennis-Legacy-Full-Game-Manual-${manual.meta.locale.toUpperCase()}.pdf`
  document.body.appendChild(anchor)
  anchor.click()
  anchor.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), 1500)
}
