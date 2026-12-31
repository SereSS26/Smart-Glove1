// Pagina PDF se desenează dintr-o bucată.
//
// pdf.js o desenează în felii, câte una pe cadru. În motorul Safari, când telefonul e ocupat, o felie pornește uneori
// din alt loc decât a rămas cea dinainte și rândurile ajung unele peste altele (14 din 750 de desene, la probă).
// Cu intenția „print” desenul nu se mai oprește între cadre (0 din 750), iar imaginea e aceeași.
import { getDocument as open } from './pdf.original.min.mjs';

export * from './pdf.original.min.mjs';

export function getDocument(source) {
  const task = open(source);
  const document = task.promise.then((pdf) => {
    const getPage = pdf.getPage.bind(pdf);
    pdf.getPage = async (number) => {
      const page = await getPage(number);
      const render = page.render.bind(page);
      page.render = (options) => render({ intent: 'print', ...options });
      return page;
    };
    return pdf;
  });
  return { promise: document, destroy: () => task.destroy() };
}
