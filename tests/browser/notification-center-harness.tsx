import React from 'react'
import {createRoot} from 'react-dom/client'
import {BrowserRouter,Routes,Route,Link,useLocation} from 'react-router'
import '../../src/i18n'
import NotificationsPage from '../../src/pages/manager/Notifications'
import OverviewPage from '../../src/pages/dashboard/Overview'
import GameHeader from '../../src/components/layout/GameHeader'
function Destination(){const location=useLocation();return <><GameHeader title="Fixture destination"/><main><output data-testid="destination">{location.pathname+location.search}</output><Link to="/game/notifications">Return to notifications</Link></main></>}
createRoot(document.getElementById('root')!).render(<BrowserRouter><Routes><Route path="/game/notifications" element={<NotificationsPage/>}/><Route path="/game/overview-design-test" element={<OverviewPage/>}/><Route path="/game/*" element={<Destination/>}/></Routes></BrowserRouter>)
